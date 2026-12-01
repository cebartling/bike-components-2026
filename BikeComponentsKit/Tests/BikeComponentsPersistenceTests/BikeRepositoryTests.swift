import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private func id(_ last: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", last))!
}

private func bike(_ last: Int, _ gearID: String?) -> Bike {
    Bike(id: id(last), gearID: gearID)
}

/// `BikeRepository.merge(_:)`'s rules for bikes gone since `bikes()` was read. The SwiftData
/// store runs these too when it arrives (ADR-0012).
struct `Merging bikes` {
    @Test func `a merge whose winner is gone keeps its losers, and the other merges apply`() async throws {
        let repository = FakeBikeRepository(
            bikes: [bike(2, "b1"), bike(3, "b1"), bike(4, "b2"), bike(5, "b2")],
            failures: [:],
        )

        try await repository.merge([
            BikeMerge(winner: id(1), losers: [id(2), id(3)]),
            BikeMerge(winner: id(4), losers: [id(5)]),
        ])

        #expect(repository.storedBikes == [bike(2, "b1"), bike(3, "b1"), bike(4, "b2")])
    }

    @Test func `a loser already gone is ignored`() async throws {
        let repository = FakeBikeRepository(bikes: [bike(1, "b1"), bike(3, "b1")], failures: [:])

        try await repository.merge([BikeMerge(winner: id(1), losers: [id(2), id(3)])])

        #expect(repository.storedBikes == [bike(1, "b1")])
    }
}
