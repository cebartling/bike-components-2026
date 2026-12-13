import BikeComponentsCore
import Foundation
import Testing

// `ComponentRepository`'s rules, run against each `AppDataImplementation` (ADR-0012).

struct `Reading components` {
    @Test(arguments: AppDataImplementation.allCases)
    func `components are read with their installations and service records`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain, name: "Race chain")
        let tyre = Component.fixture(.tyreID, .tyre)
        let installations: [Installation] = [
            .fixture(2, of: .chainID, on: .bike2, from: .daysAgo(20), to: nil),
            .fixture(1, of: .chainID, on: .bike1, from: .daysAgo(30), to: .daysAgo(20)),
        ]
        let records: [ServiceRecord] = [.fixture(3, of: .chainID, on: .daysAgo(10), notes: "Waxed")]
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [tyre, chain],
            installations: installations,
            serviceRecords: records,
        )

        #expect(try await sortedComponents(repositories.components) == [
            .fixture(chain, installations, records: records),
            .fixture(tyre),
        ])
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `an installation whose bike hasn't arrived is skipped, so its component reads as a spare`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1)],
            components: [chain],
            installations: [.fixture(1, of: .chainID, on: .bike2, from: .daysAgo(10), to: nil)],
        )

        #expect(try await sortedComponents(repositories.components) == [.fixture(chain)])
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `installations and service records whose component hasn't arrived are skipped`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1)],
            installations: [.fixture(1, of: .chainID, on: .bike1, from: .daysAgo(10), to: nil)],
            serviceRecords: [.fixture(2, of: .chainID, on: .daysAgo(5))],
        )

        #expect(try await repositories.components.components().isEmpty)
    }
}

struct `Adding a component` {
    @Test(arguments: AppDataImplementation.allCases)
    func `a spare is added beside the other components`(_ implementation: AppDataImplementation) async throws {
        let tyre = Component.fixture(.tyreID, .tyre)
        let repositories = try implementation.repositories(bikes: [.fixture(.bike1)], components: [tyre])
        let spare = ComponentHistory.fixture(.fixture(.chainID, .chain, name: "Spare chain"))

        let outcome = try await repositories.components.add(spare)

        #expect(outcome == .added)
        #expect(try await sortedComponents(repositories.components) == [spare, .fixture(tyre)])
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `a component is added with its installation and service records`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(bikes: [.fixture(.bike1)])
        var added = ComponentHistory.fixture(.fixture(.chainID, .chain))
        try added.install(on: .bike1, at: .daysAgo(1), now: .appDataNow)
        try added.addServiceRecord(at: .daysAgo(1), notes: "Waxed", now: .appDataNow)

        let outcome = try await repositories.components.add(added)

        #expect(outcome == .added)
        #expect(try await sortedComponents(repositories.components) == [added])
    }

    /// ADR-0018: a distance stays in the unit typed. `Measurement`'s `==` converts units, so the
    /// unit is checked on its own.
    @Test(arguments: AppDataImplementation.allCases, [UnitLength.kilometers, .miles])
    func `an interval's distance is kept in the unit typed`(
        _ implementation: AppDataImplementation,
        unit: UnitLength,
    ) async throws {
        let repositories = try implementation.repositories(bikes: [])
        let interval = try #require(ServiceInterval(
            distance: Measurement(value: 3000, unit: unit),
            rideTime: nil,
            months: nil,
        ))
        let component = Component(
            id: .chainID,
            kind: .chain,
            name: nil,
            brand: nil,
            model: nil,
            notes: nil,
            purchased: nil,
            retired: nil,
            interval: interval,
        )

        _ = try await repositories.components.add(.fixture(component))

        let distance = try await repositories.components.components().first?.component.interval?.distance
        #expect(distance?.value == 3000)
        #expect(distance?.unit == unit)
    }

    /// A repeated tap or a retried save: the first add stored it, so the second writes nothing.
    @Test(arguments: AppDataImplementation.allCases)
    func `adding a component already stored writes nothing and reports it added`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(bikes: [.fixture(.bike1)])
        var added = ComponentHistory.fixture(.fixture(.chainID, .chain))
        try added.install(on: .bike1, at: .daysAgo(1), now: .appDataNow)
        try added.addServiceRecord(at: .daysAgo(1), notes: "Waxed", now: .appDataNow)
        var again = ComponentHistory.fixture(.fixture(.chainID, .chain, name: "Second tap"))
        try again.install(on: .bike1, at: .daysAgo(2), now: .appDataNow)

        _ = try await repositories.components.add(added)
        let outcome = try await repositories.components.add(again)

        #expect(outcome == .added)
        #expect(try await sortedComponents(repositories.components) == [added])
    }

    /// The stored `UUID` is checked before the bikes, so a repeat whose bike was merged away
    /// since the first add still reports what happened: the component was added.
    @Test(arguments: AppDataImplementation.allCases)
    func `adding a component again after its bike was merged away still reports it added`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(bikes: [.fixture(.bike1), .fixture(.bike2)])
        var added = ComponentHistory.fixture(.fixture(.chainID, .chain))
        try added.install(on: .bike2, at: .daysAgo(1), now: .appDataNow)

        _ = try await repositories.components.add(added)
        try await repositories.bikes.merge([BikeMerge(winner: .bike1, losers: [.bike2])])
        let outcome = try await repositories.components.add(added)

        #expect(outcome == .added)
        let stored = try await sortedComponents(repositories.components)
        #expect(stored.map(\.component) == [added.component])
        #expect(stored.first?.bikeID == .bike1)
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `a component added on a bike that is gone adds nothing and reports the bike gone`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(bikes: [.fixture(.bike1)])
        var added = ComponentHistory.fixture(.fixture(.chainID, .chain))
        try added.install(on: .bike2, at: .daysAgo(1), now: .appDataNow)

        let outcome = try await repositories.components.add(added)

        #expect(outcome == .bikeGone)
        #expect(try await repositories.components.components().isEmpty)
    }
}

struct `Deleting a component` {
    @Test(arguments: AppDataImplementation.allCases)
    func `a delete removes the component with its history and keeps the others`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let tyre = Component.fixture(.tyreID, .tyre)
        let tyreInstallation = Installation.fixture(3, of: .tyreID, on: .bike1, from: .daysAgo(30), to: nil)
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.chainID, .chain), tyre],
            installations: [.fixture(1, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil), tyreInstallation],
            serviceRecords: [.fixture(2, of: .chainID, on: .daysAgo(10))],
        )

        try await repositories.components.deleteComponent(.chainID)

        #expect(try await sortedComponents(repositories.components) == [.fixture(tyre, [tyreInstallation])])
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `deleting a component that is already gone succeeds and deletes nothing`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let tyre = Component.fixture(.tyreID, .tyre)
        let repositories = try implementation.repositories(bikes: [], components: [tyre])

        try await repositories.components.deleteComponent(.chainID)

        #expect(try await sortedComponents(repositories.components) == [.fixture(tyre)])
    }
}
