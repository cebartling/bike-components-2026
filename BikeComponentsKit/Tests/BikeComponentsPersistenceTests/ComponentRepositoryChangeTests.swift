import BikeComponentsCore
import Foundation
import Testing

/// `ComponentRepository.change(_:_:now:)`, run against each `AppDataImplementation`
/// (ADR-0012). Core's tests check what each rule does; these check what the store writes.
struct `Changing a stored component` {
    @Test(arguments: AppDataImplementation.allCases)
    func `a change applies its rule to the stored component and returns it as the store then reads it`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.chainID, .chain)],
        )

        let outcome = try await repositories.components.change(
            .chainID,
            .install(onBike: .bike1, start: .daysAgo(1)),
            now: .appDataNow,
        )

        let read = try #require(try await repositories.components.components().first)
        #expect(outcome == .changed(read))
        #expect(read.bikeID == .bike1)
    }

    /// Every kind of write: the component's fields, and installations and service records
    /// inserted, updated and deleted. The store reads back what Core's rule made, so a write
    /// that drops or misplaces a value fails even when the outcome is built by reading it back.
    /// The tyre beside it stays as stored, so a write that reaches past the component fails too.
    @Test(arguments: AppDataImplementation.allCases, [
        ComponentChange.edit(.fixture(.chainID, .chain, name: "Race chain")),
        .move(toBike: .bike2, time: .daysAgo(10)),
        .remove(time: .daysAgo(10)),
        .editInstallation(.numbered(2), start: .daysAgo(35), end: nil),
        .deleteInstallation(.numbered(1)),
        .retire(time: .daysAgo(5)),
        .addServiceRecord(date: .daysAgo(5), notes: "Waxed"),
        .editServiceRecord(.numbered(3), date: .daysAgo(15), notes: "Cleaned"),
        .deleteServiceRecord(.numbered(3)),
    ])
    func `every change returns the component as the store then reads it`(
        _ implementation: AppDataImplementation,
        change: ComponentChange,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let installations: [Installation] = [
            .fixture(1, of: .chainID, on: .bike2, from: .daysAgo(60), to: .daysAgo(40)),
            .fixture(2, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil),
        ]
        let records: [ServiceRecord] = [.fixture(3, of: .chainID, on: .daysAgo(20))]
        let tyre = ComponentHistory.fixture(
            .fixture(.tyreID, .tyre),
            [.fixture(4, of: .tyreID, on: .bike1, from: .daysAgo(50), to: nil)],
            records: [.fixture(5, of: .tyreID, on: .daysAgo(8))],
        )
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [chain, tyre.component],
            installations: installations + tyre.installations,
            serviceRecords: records + tyre.serviceRecords,
        )

        var expected = ComponentHistory.fixture(chain, installations, records: records)
        try expected.apply(change, now: .appDataNow)

        let outcome = try await repositories.components.change(.chainID, change, now: .appDataNow)

        let stored = try await sortedComponents(repositories.components)
        let read = try #require(stored.first)
        #expect(outcome == .changed(read))
        #expect(WithoutRecordIDs(read) == WithoutRecordIDs(expected))
        #expect(Array(stored.dropFirst()) == [tyre])
    }

    /// Merged from two devices: the chain is stored open on bike 1 and on bike 2 after it, so
    /// Core reads the first as ending when the second starts. Deleting the second leaves the
    /// chain a spare, and the store reads it as one because the change writes the first's end
    /// (#83 step 3).
    @Test(arguments: AppDataImplementation.allCases)
    func `a change writes installations as Core read them, so the store reads what the change returned`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [chain],
            installations: [
                .fixture(1, of: .chainID, on: .bike1, from: .daysAgo(100), to: nil),
                .fixture(2, of: .chainID, on: .bike2, from: .daysAgo(50), to: .daysAgo(40)),
            ],
        )

        let outcome = try await repositories.components.change(
            .chainID,
            .deleteInstallation(.numbered(2)),
            now: .appDataNow,
        )

        let spare = ComponentHistory.fixture(chain, [
            .fixture(1, of: .chainID, on: .bike1, from: .daysAgo(100), to: .daysAgo(50)),
        ])
        #expect(outcome == .changed(spare))
        #expect(try await sortedComponents(repositories.components) == [spare])
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `an edit writes the component's fields and keeps its retirement`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(
            bikes: [],
            components: [.fixture(.chainID, .chain, retired: .daysAgo(5))],
        )
        let interval = try #require(ServiceInterval(
            distance: Measurement(value: 3000, unit: .kilometers),
            rideTime: .seconds(100 * 3600),
            months: 12,
        ))
        func cassette(retired: Date?) -> Component {
            Component(
                id: .chainID,
                kind: .cassette,
                name: "Race cassette",
                brand: "Shimano",
                model: "CS-R8100",
                notes: "11-34",
                purchased: .daysAgo(40),
                retired: retired,
                interval: interval,
            )
        }

        _ = try await repositories.components.change(.chainID, .edit(cassette(retired: nil)), now: .appDataNow)

        #expect(try await repositories.components.components().map(\.component) == [cassette(retired: .daysAgo(5))])
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `a change the rules refuse writes nothing and reports why`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let installations: [Installation] = [
            .fixture(1, of: .chainID, on: .bike1, from: .daysAgo(30), to: .daysAgo(20)),
        ]
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1)],
            components: [chain],
            installations: installations,
        )

        let outcome = try await repositories.components.change(.chainID, .remove(time: .daysAgo(10)), now: .appDataNow)

        #expect(outcome == .refused(.notInstalled))
        #expect(try await sortedComponents(repositories.components) == [.fixture(chain, installations)])
    }

    /// A component deleted here or on another device is never re-created (ADR-0034).
    @Test(arguments: AppDataImplementation.allCases)
    func `a change to a component that is gone writes nothing and reports it gone`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let tyre = Component.fixture(.tyreID, .tyre)
        let repositories = try implementation.repositories(bikes: [.fixture(.bike1)], components: [tyre])

        let outcome = try await repositories.components.change(
            .chainID,
            .edit(.fixture(.chainID, .chain, name: "Deleted")),
            now: .appDataNow,
        )

        #expect(outcome == .componentGone)
        #expect(try await sortedComponents(repositories.components) == [.fixture(tyre)])
    }

    /// The outcomes are checked in order: the component, the target bike, then the rule. A
    /// retired component's install would be refused, but its bike is gone first.
    @Test(arguments: AppDataImplementation.allCases)
    func `a gone component is reported before a gone bike, and a gone bike before a refusal`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.tyreID, .tyre, retired: .daysAgo(5))],
        )

        let goneComponent = try await repositories.components.change(
            .chainID,
            .install(onBike: .bike2, start: .daysAgo(1)),
            now: .appDataNow,
        )
        let goneBike = try await repositories.components.change(
            .tyreID,
            .install(onBike: .bike2, start: .daysAgo(1)),
            now: .appDataNow,
        )

        #expect(goneComponent == .componentGone)
        #expect(goneBike == .bikeGone)
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `an install or a move onto a bike that is gone writes nothing and reports the bike gone`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let tyre = Component.fixture(.tyreID, .tyre)
        let onBike1: [Installation] = [.fixture(1, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil)]
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1)],
            components: [chain, tyre],
            installations: onBike1,
        )

        let moved = try await repositories.components.change(
            .chainID,
            .move(toBike: .bike2, time: .daysAgo(1)),
            now: .appDataNow,
        )
        let installed = try await repositories.components.change(
            .tyreID,
            .install(onBike: .bike2, start: .daysAgo(1)),
            now: .appDataNow,
        )

        #expect(moved == .bikeGone)
        #expect(installed == .bikeGone)
        #expect(try await sortedComponents(repositories.components) == [.fixture(chain, onBike1), .fixture(tyre)])
    }
}

/// A history without its installations' and service records' `UUID`s, to compare one the
/// store wrote with one Core made: a change that adds a record mints a new `UUID` each time.
private struct WithoutRecordIDs: Equatable {
    struct Window: Equatable {
        let bikeID: UUID
        let start: Date
        let end: Date?
    }

    struct Service: Equatable {
        let date: Date
        let notes: String?
    }

    let component: Component
    let installations: [Window]
    let serviceRecords: [Service]

    init(_ history: ComponentHistory) {
        component = history.component
        installations = history.installations.map { Window(bikeID: $0.bikeID, start: $0.start, end: $0.end) }
        serviceRecords = history.serviceRecords.map { Service(date: $0.date, notes: $0.notes) }
    }
}
