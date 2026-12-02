import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private func id(_ last: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", last))!
}

private func bike(_ last: Int, _ gearID: String?, name: String? = nil) -> Bike {
    Bike(id: id(last), gearID: gearID, name: name)
}

/// Which `BikeRepository` a shared test builds (ADR-0012): each test builds a new one.
enum BikeRepositoryImplementation: CaseIterable {
    case fake, store

    func repository(with bikes: [Bike]) throws -> any BikeRepository {
        switch self {
        case .fake: FakeBikeRepository(bikes: bikes, failures: [:])
        case .store: try inMemoryStore(with: bikes)
        }
    }
}

/// Every bike, by `UUID`, so the implementations' orders don't matter.
private func sortedBikes(_ repository: any BikeRepository) async throws -> [Bike] {
    try await repository.bikes().sorted { $0.id < $1.id }
}

/// `BikeRepository`'s rules, run against the fake and the SwiftData store (ADR-0012).
struct `Bike repository` {
    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `bikes are read as stored`(_ implementation: BikeRepositoryImplementation) async throws {
        let bikes = [bike(1, "b1", name: "Gravel Machine"), bike(2, nil)]
        let repository = try implementation.repository(with: bikes)

        #expect(try await sortedBikes(repository) == bikes)
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a merge deletes the losers and keeps the winner's fields`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [
            bike(1, "b1", name: "Winner"), bike(2, "b1", name: "Loser"), bike(3, "b2"),
        ])

        try await repository.merge([BikeMerge(winner: id(1), losers: [id(2)])])

        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "Winner"), bike(3, "b2")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `an unnamed winner keeps the first named loser's name`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [
            bike(1, "b1"), bike(2, "b1"), bike(3, "b1", name: "Third"), bike(4, "b1", name: "Fourth"),
        ])

        try await repository.merge([BikeMerge(winner: id(1), losers: [id(2), id(3), id(4)])])

        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "Third")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a merge whose winner is gone keeps its losers, and the other merges apply`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [
            bike(2, "b1"), bike(3, "b1"), bike(4, "b2"), bike(5, "b2"),
        ])

        try await repository.merge([
            BikeMerge(winner: id(1), losers: [id(2), id(3)]),
            BikeMerge(winner: id(4), losers: [id(5)]),
        ])

        #expect(try await sortedBikes(repository) == [bike(2, "b1"), bike(3, "b1"), bike(4, "b2")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a loser already gone is ignored`(_ implementation: BikeRepositoryImplementation) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1"), bike(3, "b1", name: "Third")])

        try await repository.merge([BikeMerge(winner: id(1), losers: [id(2), id(3)])])

        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "Third")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `unlinking clears every gear ID and keeps the bikes and their names`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [
            bike(1, "b1", name: "Gravel Machine"), bike(2, "b2"), bike(3, nil, name: "Unlinked"),
        ])

        try await repository.unlinkAll()

        #expect(try await sortedBikes(repository) == [
            bike(1, nil, name: "Gravel Machine"), bike(2, nil), bike(3, nil, name: "Unlinked"),
        ])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `unlinking an empty store succeeds`(_ implementation: BikeRepositoryImplementation) async throws {
        let repository = try implementation.repository(with: [])

        try await repository.unlinkAll()

        #expect(try await repository.bikes().isEmpty)
    }
}
