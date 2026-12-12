import BikeComponentsCore
@testable import BikeComponentsPersistence
import Foundation
import SwiftData

/// A new in-memory store holding `bikes`, with its own container (ADR-0012). The bikes are
/// written through a separate context, as another device's would arrive, and the returned
/// adapter keeps the container alive.
func inMemoryStore(with bikes: [Bike]) throws -> AppDataStore {
    try inMemoryStore(withRecords: bikes.map { BikeRecord(uuid: $0.id, gearID: $0.gearID, name: $0.name) })
}

/// A new in-memory store holding `records` as given, for records no `Bike` can make.
func inMemoryStore(withRecords records: [BikeRecord]) throws -> AppDataStore {
    try inMemoryStore { context in
        for record in records {
            context.insert(record)
        }
    }.store
}

/// A new in-memory store holding app data as stored, so installations can break Core's rules
/// together. Each installation is linked to its component and its bike, and each service record
/// to its component, when they are given; one whose parent isn't is left without it, waiting
/// for it to arrive (ADR-0009).
func inMemoryStore(
    bikes: [Bike],
    components: [Component],
    installations: [Installation],
    serviceRecords: [ServiceRecord],
) throws -> (container: ModelContainer, store: AppDataStore) {
    try inMemoryStore { context in
        var bikeRecords: [UUID: BikeRecord] = [:]
        for bike in bikes {
            let record = BikeRecord(uuid: bike.id, gearID: bike.gearID, name: bike.name)
            context.insert(record)
            bikeRecords[bike.id] = record
        }
        var componentRecords: [UUID: ComponentRecord] = [:]
        for component in components {
            let record = ComponentRecord(uuid: component.id)
            context.insert(record)
            record.kind = component.kind.rawValue
            record.name = component.name
            record.brand = component.brand
            record.model = component.model
            record.notes = component.notes
            record.purchased = component.purchased
            record.retired = component.retired
            record.intervalDistance = component.interval?.distance?.value
            record.intervalDistanceUnit = component.interval?.distance?.unit.symbol
            record.intervalRideTimeSeconds = component.interval?.rideTime.map { Double($0.components.seconds) }
            record.intervalMonths = component.interval?.months
            componentRecords[component.id] = record
        }
        for installation in installations {
            let record = InstallationRecord(uuid: installation.id, start: installation.start, end: installation.end)
            context.insert(record)
            record.component = componentRecords[installation.componentID]
            record.bike = bikeRecords[installation.bikeID]
        }
        for serviceRecord in serviceRecords {
            let record = ServiceRecordRecord(
                uuid: serviceRecord.id,
                date: serviceRecord.date,
                notes: serviceRecord.notes,
            )
            context.insert(record)
            record.component = componentRecords[serviceRecord.componentID]
        }
    }
}

/// A new in-memory store (ADR-0012) holding what `seed` inserts through a context of its own,
/// as another device's records would arrive. The container is returned for a test that reads
/// the store through its own context; the store keeps it alive either way.
func inMemoryStore(
    seeding seed: (ModelContext) throws -> Void,
) throws -> (container: ModelContainer, store: AppDataStore) {
    let container = try AppDataSchema.container(
        ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none),
    )
    let seeding = ModelContext(container)
    try seed(seeding)
    try seeding.save()
    return (container, AppDataStore(container: container))
}
