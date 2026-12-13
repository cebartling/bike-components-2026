import BikeComponentsCore
import Foundation
import Testing

/// `BikeRepository`'s deletion and merges with components (ADR-0031, ADR-0009, ADR-0034), run
/// against each `AppDataImplementation` (ADR-0012).
struct `Bike repository with components` {
    @Test(arguments: AppDataImplementation.allCases)
    func `deleting a bike deletes the components on it with their installations and service records`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let tyre = Component.fixture(.tyreID, .tyre)
        let tyreInstallation = Installation.fixture(4, of: .tyreID, on: .bike2, from: .daysAgo(30), to: nil)
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [.fixture(.chainID, .chain), tyre],
            installations: [
                .fixture(1, of: .chainID, on: .bike2, from: .daysAgo(60), to: .daysAgo(40)),
                .fixture(2, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil),
                tyreInstallation,
            ],
            serviceRecords: [.fixture(3, of: .chainID, on: .daysAgo(10))],
        )

        try await repositories.bikes.delete(.bike1)

        #expect(try await repositories.bikes.bikes() == [.fixture(.bike2)])
        #expect(try await sortedComponents(repositories.components) == [.fixture(tyre, [tyreInstallation])])
    }

    /// Moved off it, a spare and retired: each loses its installations on the bike and the
    /// wear they counted, and keeps its service records (ADR-0034).
    @Test(arguments: AppDataImplementation.allCases)
    func `deleting a bike deletes other components' installations on it, and they keep their service records`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let tyre = Component.fixture(.tyreID, .tyre)
        let fork = Component.fixture(.forkID, .fork)
        let pedals = Component.fixture(.pedalsID, .pedals, retired: .daysAgo(10))
        let tyreOnBike2 = Installation.fixture(2, of: .tyreID, on: .bike2, from: .daysAgo(20), to: nil)
        let tyreRecord = ServiceRecord.fixture(3, of: .tyreID, on: .daysAgo(5))
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [tyre, fork, pedals],
            installations: [
                .fixture(1, of: .tyreID, on: .bike1, from: .daysAgo(50), to: .daysAgo(20)),
                tyreOnBike2,
                .fixture(4, of: .forkID, on: .bike1, from: .daysAgo(50), to: .daysAgo(40)),
                .fixture(5, of: .pedalsID, on: .bike1, from: .daysAgo(50), to: .daysAgo(10)),
            ],
            serviceRecords: [tyreRecord],
        )

        try await repositories.bikes.delete(.bike1)

        #expect(try await sortedComponents(repositories.components) == [
            .fixture(tyre, [tyreOnBike2], records: [tyreRecord]),
            .fixture(fork),
            .fixture(pedals),
        ])
    }

    /// Merged from two devices: stored open on both bikes, the chain is read as on the later one.
    @Test(arguments: AppDataImplementation.allCases)
    func `a component read as on another bike isn't deleted with the bike it is stored open on`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let onBike2 = Installation.fixture(2, of: .chainID, on: .bike2, from: .daysAgo(10), to: nil)
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [chain],
            installations: [.fixture(1, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil), onBike2],
        )

        try await repositories.bikes.delete(.bike1)

        #expect(try await sortedComponents(repositories.components) == [.fixture(chain, [onBike2])])
    }

    /// Merged from two devices: stored open on bike 1 and on bike 2 after it, the chain reads as
    /// a spare. Deleting bike 2 writes the first installation's end as Core read it, so the chain
    /// doesn't read as back on bike 1 (#83 step 3).
    @Test(arguments: AppDataImplementation.allCases)
    func `deleting a bike writes the other installations as Core read them, so a spare stays a spare`(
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

        try await repositories.bikes.delete(.bike2)

        #expect(try await sortedComponents(repositories.components) == [
            .fixture(chain, [.fixture(1, of: .chainID, on: .bike1, from: .daysAgo(100), to: .daysAgo(50))]),
        ])
    }

    /// Service records belong to components, so they don't move (ADR-0034).
    @Test(arguments: AppDataImplementation.allCases)
    func `a merge moves the losers' installations to the winner`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let tyre = Component.fixture(.tyreID, .tyre)
        let chainRecord = ServiceRecord.fixture(3, of: .chainID, on: .daysAgo(5))
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike1, gearID: "b1"), .fixture(.bike2, gearID: "b1")],
            components: [chain, tyre],
            installations: [
                .fixture(1, of: .chainID, on: .bike2, from: .daysAgo(30), to: nil),
                .fixture(2, of: .tyreID, on: .bike2, from: .daysAgo(60), to: .daysAgo(40)),
            ],
            serviceRecords: [chainRecord],
        )

        try await repositories.bikes.merge([BikeMerge(winner: .bike1, losers: [.bike2])])

        #expect(try await repositories.bikes.bikes() == [.fixture(.bike1, gearID: "b1")])
        #expect(try await sortedComponents(repositories.components) == [
            .fixture(
                chain,
                [.fixture(1, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil)],
                records: [chainRecord],
            ),
            .fixture(tyre, [.fixture(2, of: .tyreID, on: .bike1, from: .daysAgo(60), to: .daysAgo(40))]),
        ])
    }

    @Test(arguments: AppDataImplementation.allCases)
    func `a merge whose winner is gone leaves the losers' installations where they are`(
        _ implementation: AppDataImplementation,
    ) async throws {
        let chain = Component.fixture(.chainID, .chain)
        let onBike2 = Installation.fixture(1, of: .chainID, on: .bike2, from: .daysAgo(30), to: nil)
        let repositories = try implementation.repositories(
            bikes: [.fixture(.bike2, gearID: "b1"), .fixture(.bike3, gearID: "b1")],
            components: [chain],
            installations: [onBike2],
        )

        try await repositories.bikes.merge([BikeMerge(winner: .bike1, losers: [.bike2, .bike3])])

        #expect(try await sortedComponents(repositories.components) == [.fixture(chain, [onBike2])])
    }
}
