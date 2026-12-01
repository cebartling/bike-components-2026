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

struct `Bike merges` {
    @Test func `bikes sharing a gear ID merge into the one with the smallest UUID`() {
        let merges = BikeMerge.merges(in: [bike(3, "b1"), bike(1, "b1"), bike(2, "b1")])

        #expect(merges == [BikeMerge(winner: id(1), losers: [id(2), id(3)])])
    }

    @Test func `each shared gear ID is its own merge, ordered by winner`() {
        let merges = BikeMerge.merges(in: [bike(4, "b2"), bike(2, "b1"), bike(3, "b2"), bike(1, "b1")])

        #expect(merges == [
            BikeMerge(winner: id(1), losers: [id(2)]),
            BikeMerge(winner: id(3), losers: [id(4)]),
        ])
    }

    @Test func `a UUID listed twice is one bike, never its own loser`() {
        let merges = BikeMerge.merges(in: [bike(1, "b1"), bike(1, "b1"), bike(2, "b1")])

        #expect(merges == [BikeMerge(winner: id(1), losers: [id(2)])])
    }

    @Test(arguments: [
        [bike(1, "b1"), bike(1, "b1")],
        [bike(1, "b1"), bike(2, "b2")],
        [bike(1, nil), bike(2, nil)],
        [bike(1, ""), bike(2, "")],
        [bike(1, "b1"), bike(2, nil)],
        [],
    ])
    func `bikes with no gear ID in common are not merged`(bikes: [Bike]) {
        #expect(BikeMerge.merges(in: bikes).isEmpty)
    }
}

struct `Reconciling bikes` {
    @Test func `every duplicate is merged in one call, keeping the other bikes`() async throws {
        let repository = FakeBikeRepository(
            bikes: [bike(1, "b1"), bike(2, "b1"), bike(3, "b2"), bike(4, "b2"), bike(5, nil), bike(6, "b3")],
            failures: [:],
        )

        try await ReconcileBikes(repository: repository).run()

        #expect(repository.calls == [.bikes, .merge])
        #expect(repository.storedBikes == [bike(1, "b1"), bike(3, "b2"), bike(5, nil), bike(6, "b3")])
    }

    @Test func `no duplicates writes nothing`() async throws {
        let repository = FakeBikeRepository(bikes: [bike(1, "b1"), bike(2, nil), bike(3, nil)], failures: [:])

        try await ReconcileBikes(repository: repository).run()

        #expect(repository.calls == [.bikes])
    }

    @Test(arguments: [FakeBikeRepository.Method.bikes, .merge])
    func `a failed store call is thrown`(method: FakeBikeRepository.Method) async throws {
        let failure = RepositoryError.storeFailed(detail: "NSCocoaErrorDomain 134030")
        let repository = FakeBikeRepository(bikes: [bike(1, "b1"), bike(2, "b1")], failures: [method: failure])

        await #expect(throws: failure) {
            try await ReconcileBikes(repository: repository).run()
        }

        #expect(repository.calls == (method == .bikes ? [.bikes] : [.bikes, .merge]))
        #expect(repository.storedBikes == [bike(1, "b1"), bike(2, "b1")])
    }
}
