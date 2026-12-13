import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation

// Bikes, components and a fixed time for the shared tests of components. Static members, so
// they don't clash with other files' private helpers of the same names.

extension Date {
    /// The fixed time the shared tests of components run at.
    static let appDataNow = Date(timeIntervalSince1970: 1_700_000_000)

    /// `days` before `appDataNow`.
    static func daysAgo(_ days: Double) -> Date {
        appDataNow.addingTimeInterval(-days * 24 * 3600)
    }
}

extension UUID {
    static let bike1 = numbered(0xB1)
    static let bike2 = numbered(0xB2)
    static let bike3 = numbered(0xB3)
    static let chainID = numbered(0xC1)
    static let tyreID = numbered(0xC2)
    static let forkID = numbered(0xC3)
    static let pedalsID = numbered(0xC4)

    /// A `UUID` ending in `number`, for installations and service records.
    static func numbered(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", number))!
    }
}

extension Bike {
    static func fixture(_ id: UUID, gearID: String? = nil) -> Bike {
        Bike(id: id, gearID: gearID, name: nil)
    }
}

extension Component {
    static func fixture(_ id: UUID, _ kind: ComponentKind, name: String? = nil, retired: Date? = nil) -> Component {
        Component(
            id: id,
            kind: kind,
            name: name,
            brand: nil,
            model: nil,
            notes: nil,
            purchased: nil,
            retired: retired,
            interval: nil,
        )
    }
}

extension Installation {
    /// Numbered, so a test knows its `UUID`.
    static func fixture(
        _ number: Int,
        of component: UUID,
        on bike: UUID,
        from start: Date,
        to end: Date?,
    ) -> Installation {
        Installation(id: .numbered(number), componentID: component, bikeID: bike, start: start, end: end)
    }
}

extension ServiceRecord {
    /// Numbered, so a test knows its `UUID`.
    static func fixture(_ number: Int, of component: UUID, on date: Date, notes: String? = nil) -> ServiceRecord {
        ServiceRecord(id: .numbered(number), componentID: component, date: date, notes: notes)
    }
}

extension ComponentHistory {
    static func fixture(
        _ component: Component,
        _ installations: [Installation] = [],
        records: [ServiceRecord] = [],
    ) -> ComponentHistory {
        ComponentHistory(component: component, installations: installations, serviceRecords: records)
    }
}

/// Every component, by `UUID`, so the implementations' orders don't matter.
func sortedComponents(_ repository: any ComponentRepository) async throws -> [ComponentHistory] {
    try await repository.components().sorted { $0.component.id < $1.component.id }
}

/// Which implementation a shared test of components builds (ADR-0012): both ports over one
/// store, as `AppDataStore` implements them, so bike deletion and merges are checked against
/// components too (ADR-0034). Each test builds new ones from records as stored, which can break
/// Core's rules together or wait for their parents (ADR-0009).
///
/// Installations waiting for their bike can't be checked through the ports: in the store one
/// has no bike yet, so a bike inserted later doesn't link it. `App data store with components`
/// checks in the store itself that a change and a bike deletion keep them, and that a change
/// writes a repair however it came about.
enum AppDataImplementation: CaseIterable {
    case fake, store

    func repositories(
        bikes: [Bike],
        components: [Component] = [],
        installations: [Installation] = [],
        serviceRecords: [ServiceRecord] = [],
    ) throws -> (bikes: any BikeRepository, components: any ComponentRepository) {
        switch self {
        case .fake:
            let data = FakeAppData(
                bikes: bikes,
                components: components,
                installations: installations,
                serviceRecords: serviceRecords,
            )
            return (FakeBikeRepository(data: data, failures: [:]), FakeComponentRepository(data: data, failures: [:]))
        case .store:
            let store = try inMemoryStore(
                bikes: bikes,
                components: components,
                installations: installations,
                serviceRecords: serviceRecords,
            ).store
            return (store, store)
        }
    }
}
