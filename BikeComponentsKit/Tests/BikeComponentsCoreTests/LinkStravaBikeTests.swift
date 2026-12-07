import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)
private let hour: TimeInterval = 3600

private func id(_ last: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", last))!
}

/// A cache whose last completed sync was `age` ago, caching `bikes`.
private func cache(
    _ bikes: [StravaBike],
    syncedAgo age: TimeInterval = hour,
    failures: [FakeStravaCache.Method: RepositoryError] = [:],
) -> FakeStravaCache {
    let synced = now.addingTimeInterval(-age)
    let snapshot = StravaSnapshot(
        bikes: Dictionary(uniqueKeysWithValues: bikes.map { ($0.gearID, .init(value: $0, seenBy: synced)) }),
        rides: [:],
        state: SyncState(lastCompletedSync: synced, inProgress: nil),
    )
    return FakeStravaCache(snapshot: snapshot, failures: failures)
}

/// A link whose store call `method` fails, and the store calls it makes.
struct FailedCall: Sendable {
    let target: LinkTarget
    let method: FakeBikeRepository.Method
    let calls: [FakeBikeRepository.Method]
}

/// ADR-0024, ADR-0026, ADR-0030, ADR-0031: linking a cached Strava bike.
struct `Linking a Strava bike` {
    private let stravaBike = StravaBike.fixture(gearID: "b1", name: "Strava name")

    private func link(
        _ target: LinkTarget,
        repository: FakeBikeRepository,
        cache: FakeStravaCache,
    ) async throws(RepositoryError) -> LinkOutcome {
        try await LinkStravaBike(repository: repository, cache: cache).run(stravaBike, as: target, now: now)
    }

    @Test func `a new bike is inserted with the typed name, never Strava's`() async throws {
        let repository = FakeBikeRepository(bikes: [], failures: [:])

        let outcome = try await link(.newBike(name: " Gravel "), repository: repository, cache: cache([stravaBike]))

        let inserted = try #require(repository.storedBikes.first)
        #expect(outcome == .linked)
        #expect(repository.calls == [.bikes, .insert])
        #expect(repository.storedBikes.count == 1)
        #expect(inserted.gearID == "b1")
        #expect(inserted.name == "Gravel")
    }

    @Test func `a new bike without a typed name has none`() async throws {
        let repository = FakeBikeRepository(bikes: [], failures: [:])

        _ = try await link(.newBike(name: nil), repository: repository, cache: cache([stravaBike]))

        #expect(repository.storedBikes.map(\.name) == [nil])
    }

    @Test func `an existing bike gets the gear ID and keeps its stored name`() async throws {
        let repository = FakeBikeRepository(
            bikes: [Bike(id: id(1), gearID: nil, name: "Stored name"), Bike(id: id(2), gearID: nil, name: nil)],
            failures: [:],
        )

        let outcome = try await link(.existingBike(id(1)), repository: repository, cache: cache([stravaBike]))

        #expect(outcome == .linked)
        #expect(repository.calls == [.bikes, .save])
        #expect(repository.storedBikes == [
            Bike(id: id(1), gearID: "b1", name: "Stored name"),
            Bike(id: id(2), gearID: nil, name: nil),
        ])
    }

    @Test func `an existing bike that is gone is reported, inserting nothing`() async throws {
        let repository = FakeBikeRepository(bikes: [Bike(id: id(2), gearID: nil, name: nil)], failures: [:])

        let outcome = try await link(.existingBike(id(1)), repository: repository, cache: cache([stravaBike]))

        #expect(outcome == .gone)
        #expect(repository.calls == [.bikes])
        #expect(repository.storedBikes == [Bike(id: id(2), gearID: nil, name: nil)])
    }

    /// A link queued behind a sync can find its bike linked since, by an earlier queued link or
    /// another device: it never replaces that link. Checked before the link list, so a bike
    /// already holding this Strava bike's gear ID reads as linked too.
    @Test(arguments: ["b0", "b1"])
    func `an existing bike linked since is reported, writing nothing`(gearID: String) async throws {
        let linked = Bike(id: id(1), gearID: gearID, name: nil)
        let repository = FakeBikeRepository(bikes: [linked], failures: [:])

        let outcome = try await link(
            .existingBike(id(1)),
            repository: repository,
            cache: cache([stravaBike, .fixture(gearID: "b0")]),
        )

        #expect(outcome == .alreadyLinked)
        #expect(repository.calls == [.bikes])
        #expect(repository.storedBikes == [linked])
    }

    /// A link queued behind a sync can run after a disconnect deleted the cache and unlinked
    /// every bike (ADR-0025), or after the 48 hours (ADR-0024): it must not link again.
    @Test(arguments: [LinkTarget.newBike(name: nil), .existingBike(id(1))])
    func `a Strava bike the link list no longer offers is refused, writing nothing`(target: LinkTarget) async throws {
        let unlinked = Bike(id: id(1), gearID: nil, name: nil)
        let caches = [
            cache([]),
            cache([stravaBike], syncedAgo: 48 * hour),
            FakeStravaCache(snapshot: .empty, failures: [:]),
        ]

        for cache in caches {
            let repository = FakeBikeRepository(bikes: [unlinked], failures: [:])

            let outcome = try await link(target, repository: repository, cache: cache)

            #expect(outcome == .notOffered)
            #expect(repository.calls == [.bikes])
            #expect(repository.storedBikes == [unlinked])
        }
    }

    @Test(arguments: [LinkTarget.newBike(name: nil), .existingBike(id(1))])
    func `a gear ID another bike holds is refused, writing nothing`(target: LinkTarget) async throws {
        let bikes = [Bike(id: id(1), gearID: nil, name: nil), Bike(id: id(2), gearID: "b1", name: nil)]
        let repository = FakeBikeRepository(bikes: bikes, failures: [:])

        let outcome = try await link(target, repository: repository, cache: cache([stravaBike]))

        #expect(outcome == .notOffered)
        #expect(repository.calls == [.bikes])
        #expect(repository.storedBikes == bikes)
    }

    /// A store failure, or `gearIDTaken` from a bike that arrived after the read, is thrown at once:
    /// no reconciliation (`merge`) and no retry, since reconciling keeps the gear ID on its holder.
    @Test(arguments: [
        FailedCall(target: .newBike(name: nil), method: .insert, calls: [.bikes, .insert]),
        FailedCall(target: .existingBike(id(1)), method: .save, calls: [.bikes, .save]),
        FailedCall(target: .existingBike(id(1)), method: .bikes, calls: [.bikes]),
    ], [RepositoryError.gearIDTaken(heldBy: id(2)), .storeFailed(detail: "NSCocoaErrorDomain 134030")])
    func `a failed store call is thrown at once`(call: FailedCall, failure: RepositoryError) async throws {
        let unlinked = Bike(id: id(1), gearID: nil, name: nil)
        let repository = FakeBikeRepository(bikes: [unlinked], failures: [call.method: failure])

        await #expect(throws: failure) {
            try await link(call.target, repository: repository, cache: cache([stravaBike]))
        }

        #expect(repository.calls == call.calls)
        #expect(repository.storedBikes == [unlinked])
    }

    @Test func `a failed cache load is thrown, writing nothing`() async throws {
        let failure = RepositoryError.unreadableRecord(detail: "cache version 0")
        let repository = FakeBikeRepository(bikes: [], failures: [:])
        let failing = cache([stravaBike], failures: [.load: failure])

        await #expect(throws: failure) {
            try await link(.newBike(name: nil), repository: repository, cache: failing)
        }

        #expect(repository.calls.isEmpty)
    }
}
