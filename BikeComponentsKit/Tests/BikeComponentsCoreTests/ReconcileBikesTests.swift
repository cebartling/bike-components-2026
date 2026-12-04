import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private func id(_ last: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", last))!
}

private func bike(_ last: Int, _ gearID: String?) -> Bike {
    Bike(id: id(last), gearID: gearID, name: nil)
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

        let merged = try await ReconcileBikes(repository: repository).run()

        #expect(merged)
        #expect(repository.calls == [.bikes, .merge])
        #expect(repository.storedBikes == [bike(1, "b1"), bike(3, "b2"), bike(5, nil), bike(6, "b3")])
    }

    @Test func `no duplicates writes nothing`() async throws {
        let repository = FakeBikeRepository(bikes: [bike(1, "b1"), bike(2, nil), bike(3, nil)], failures: [:])

        let merged = try await ReconcileBikes(repository: repository).run()

        #expect(!merged)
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

private func named(_ last: Int, _ name: String?) -> Bike {
    Bike(id: id(last), gearID: "b1", name: name)
}

private func stored(_ bikes: Bike...) -> [UUID: Bike] {
    Dictionary(uniqueKeysWithValues: bikes.map { ($0.id, $0) })
}

/// ADR-0026: the name a merged bike keeps.
struct `Names kept by a merge` {
    private let merge = BikeMerge(winner: id(1), losers: [id(2), id(3), id(4)])

    @Test func `the winner keeps its own name`() {
        let bikes = stored(named(1, "Winner"), named(2, "Loser"))

        #expect(merge.keptName(in: bikes) == "Winner")
    }

    @Test func `an unnamed winner takes the first named loser in UUID order`() {
        let bikes = stored(named(1, nil), named(2, nil), named(3, "Third"), named(4, "Fourth"))

        #expect(merge.keptName(in: bikes) == "Third")
    }

    @Test func `a loser that is gone is skipped`() {
        let bikes = stored(named(1, nil), named(3, nil), named(4, "Fourth"))

        #expect(merge.keptName(in: bikes) == "Fourth")
    }

    @Test func `no names keeps none`() {
        let bikes = stored(named(1, nil), named(2, nil), named(3, nil), named(4, nil))

        #expect(merge.keptName(in: bikes) == nil)
    }
}
