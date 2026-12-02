import BikeComponentsCore
@testable import BikeComponentsPersistence
import SwiftData

/// A new in-memory store holding `bikes`, with its own container (ADR-0012). The bikes are
/// written through a separate context, as another device's would arrive, and the returned
/// adapter keeps the container alive.
func inMemoryStore(with bikes: [Bike]) throws -> AppDataStore {
    try inMemoryStore(withRecords: bikes.map { BikeRecord(uuid: $0.id, gearID: $0.gearID, name: $0.name) })
}

/// A new in-memory store holding `records` as given, for records no `Bike` can make.
func inMemoryStore(withRecords records: [BikeRecord]) throws -> AppDataStore {
    let container = try AppDataSchema.container(
        ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none),
    )
    let seeding = ModelContext(container)
    for record in records {
        seeding.insert(record)
    }
    try seeding.save()
    return AppDataStore(container: container)
}
