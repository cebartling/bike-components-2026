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

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `an inserted bike is stored beside the others`(_ implementation: BikeRepositoryImplementation) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1")])

        try await repository.insert(bike(2, "b2", name: "Gravel Machine"))

        #expect(try await sortedBikes(repository) == [bike(1, "b1"), bike(2, "b2", name: "Gravel Machine")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `inserting a bike whose gear ID another bike holds stores nothing`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1")])

        await #expect(throws: RepositoryError.gearIDTaken(heldBy: id(1))) {
            try await repository.insert(bike(2, "b1"))
        }
        #expect(try await sortedBikes(repository) == [bike(1, "b1")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a save replaces the bike's gear ID and name`(_ implementation: BikeRepositoryImplementation) async throws {
        let repository = try implementation.repository(with: [bike(1, nil, name: "Old"), bike(2, "b2")])

        let outcome = try await repository.save(bike(1, "b1", name: "New"))

        #expect(outcome == .saved)
        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "New"), bike(2, "b2")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a save keeping the bike's own gear ID succeeds`(_ implementation: BikeRepositoryImplementation) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1")])

        let outcome = try await repository.save(bike(1, "b1", name: "Renamed"))

        #expect(outcome == .saved)
        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "Renamed")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `unlinked bikes don't hold a gear ID against each other`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(1, nil), bike(2, nil)])

        let outcome = try await repository.save(bike(1, nil, name: "Renamed"))

        #expect(outcome == .saved)
        #expect(try await sortedBikes(repository) == [bike(1, nil, name: "Renamed"), bike(2, nil)])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `saving a bike with a gear ID another bike holds changes nothing`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(1, nil, name: "Old"), bike(2, "b2")])

        await #expect(throws: RepositoryError.gearIDTaken(heldBy: id(2))) {
            try await repository.save(bike(1, "b2", name: "New"))
        }
        #expect(try await sortedBikes(repository) == [bike(1, nil, name: "Old"), bike(2, "b2")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `saving a bike that is gone inserts nothing and reports it gone`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(2, "b2")])

        let outcome = try await repository.save(bike(1, "b1", name: "Deleted"))

        #expect(outcome == .gone)
        #expect(try await sortedBikes(repository) == [bike(2, "b2")])
    }

    /// A stale copy of a bike merged away, whose gear ID its winner holds now (ADR-0031): gone,
    /// not `gearIDTaken`, so the caller doesn't reconcile and retry.
    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a bike that is gone is reported gone even when another bike holds its gear ID`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(2, "b2")])

        let outcome = try await repository.save(bike(1, "b2", name: "Stale"))

        #expect(outcome == .gone)
        #expect(try await sortedBikes(repository) == [bike(2, "b2")])
    }

    /// Only the name is written, so a stale copy of the bike can't undo a link (#4 step 4.5).
    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a rename replaces the name and keeps the stored gear ID`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1", name: "Old"), bike(2, "b2")])

        let outcome = try await repository.rename(id(1), to: "New")

        #expect(outcome == .saved)
        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "New"), bike(2, "b2")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a rename trims the name, and an empty one clears it`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1", name: "Old"), bike(2, nil, name: "Old")])

        _ = try await repository.rename(id(1), to: "  New  ")
        _ = try await repository.rename(id(2), to: " ")

        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "New"), bike(2, nil)])
    }

    /// A duplicate from another device waits for reconciliation (ADR-0009): the rename doesn't
    /// write the gear ID, so it has no gear ID check to fail.
    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a rename succeeds while another bike holds the same gear ID`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1"), bike(2, "b1")])

        let outcome = try await repository.rename(id(1), to: "New")

        #expect(outcome == .saved)
        #expect(try await sortedBikes(repository) == [bike(1, "b1", name: "New"), bike(2, "b1")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `renaming a bike that is gone inserts nothing and reports it gone`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(2, "b2")])

        let outcome = try await repository.rename(id(1), to: "Deleted")

        #expect(outcome == .gone)
        #expect(try await sortedBikes(repository) == [bike(2, "b2")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `a delete removes the bike and keeps the others`(_ implementation: BikeRepositoryImplementation) async throws {
        let repository = try implementation.repository(with: [bike(1, "b1", name: "Gone"), bike(2, "b2")])

        try await repository.delete(id(1))

        #expect(try await sortedBikes(repository) == [bike(2, "b2")])
    }

    @Test(arguments: BikeRepositoryImplementation.allCases)
    func `deleting a bike that is already gone succeeds and deletes nothing`(
        _ implementation: BikeRepositoryImplementation,
    ) async throws {
        let repository = try implementation.repository(with: [bike(2, "b2")])

        try await repository.delete(id(1))

        #expect(try await sortedBikes(repository) == [bike(2, "b2")])
    }
}
