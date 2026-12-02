import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)
private let hour: TimeInterval = 3600
private let day: TimeInterval = 24 * hour

private func ago(_ seconds: TimeInterval) -> Date {
    now.addingTimeInterval(-seconds)
}

/// The start of ride `number` in `rides(_:)`: a minute apart, the newest a minute ago.
private func start(_ number: Int) -> Date {
    ago(60 * Double(number))
}

/// `count` rides numbered from 1, newest first.
private func rides(_ count: Int) -> [StravaActivity] {
    (1 ... count).map { .fixture(id: "\($0)", start: start($0)) }
}

private func rideSource(
    _ activities: [StravaActivity],
    pageSizeCap: Int? = nil,
    interruptions: [Int: FakeRideSource.Interruption] = [:],
) -> FakeRideSource {
    FakeRideSource(activities: activities, pageSizeCap: pageSizeCap, interruptions: interruptions)
}

private func cache(
    _ snapshot: StravaSnapshot = .empty,
    failures: [FakeStravaCache.Method: RepositoryError] = [:],
) -> FakeStravaCache {
    FakeStravaCache(snapshot: snapshot, failures: failures)
}

/// A new fake per call: tests share no mutable state (ADR-0012).
private func someBikes() -> FakeBikeSource {
    FakeBikeSource(bikes: [.fixture(gearID: "b1")])
}

/// A new store with no bikes, so reconciliation has nothing to merge.
private func noAppBikes() -> FakeBikeRepository {
    FakeBikeRepository(bikes: [], failures: [:])
}

private func run(
    bikes: FakeBikeSource = someBikes(),
    rides: FakeRideSource,
    cache: FakeStravaCache,
    bikeRepository: FakeBikeRepository = noAppBikes(),
) async throws(SyncError) -> SyncOutcome {
    try await SyncStrava(bikes: bikes, rides: rides, cache: cache, bikeRepository: bikeRepository)
        .run(now: now, progress: { _ in })
}

private actor ProgressRecorder {
    var counts: [Int] = []

    func record(_ count: Int) {
        counts.append(count)
    }
}

struct `Strava sync` {
    @Test func `a first sync saves the bikes and every ride, then completes`() async throws {
        let bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1"), .fixture(gearID: "b2")])
        let cache = cache()

        let outcome = try await run(bikes: bikes, rides: rideSource(rides(3)), cache: cache)

        #expect(outcome == .completed(startedAt: now))
        #expect(cache.snapshot.bikes.keys.sorted() == ["b1", "b2"])
        #expect(cache.snapshot.rides.keys.sorted() == ["1", "2", "3"])
        #expect(cache.snapshot.state == SyncState(lastCompletedSync: now, inProgress: nil))
    }

    @Test func `an athlete with no activities completes after one request`() async throws {
        let rides = rideSource([])

        let outcome = try await run(rides: rides, cache: cache())

        #expect(outcome == .completed(startedAt: now))
        #expect(rides.requests.count == 1)
    }

    @Test func `rides are paged 200 at a time by a before cursor`() async throws {
        let rides = rideSource(rides(3))

        _ = try await run(rides: rides, cache: cache())

        #expect(rides.requests == [
            .init(before: nil, pageSize: 200),
            .init(before: start(3).addingTimeInterval(1), pageSize: 200),
        ])
    }

    @Test func `a short page doesn't end the sync`() async throws {
        // Strava's per_page maximum is undocumented; completing on a capped page would remove older rides.
        let cache = cache()

        _ = try await run(rides: rideSource(rides(5), pageSizeCap: 2), cache: cache)

        #expect(cache.snapshot.rides.keys.sorted() == ["1", "2", "3", "4", "5"])
    }

    @Test func `the oldest rides are saved when a page boundary splits their second`() async throws {
        // The second page holds only the last second of the first, so it ends the sync, and "b" is new on it.
        let activities: [StravaActivity] = [
            .fixture(id: "1", start: start(1)),
            .fixture(id: "a", start: start(2)),
            .fixture(id: "b", start: start(2)),
        ]
        let cache = cache()

        _ = try await run(rides: rideSource(activities, pageSizeCap: 2), cache: cache)

        #expect(cache.snapshot.rides.keys.sorted() == ["1", "a", "b"])
    }

    @Test func `only cycling activities are kept, and the others still move the cursor`() async throws {
        let activities: [StravaActivity] = [
            .fixture(id: "1", sportType: "Ride", start: start(1)),
            .fixture(id: "2", sportType: "Run", start: start(2)),
            .fixture(id: "3", sportType: "Run", start: start(3)),
            .fixture(id: "4", sportType: "GravelRide", start: start(4)),
        ]
        let rides = rideSource(activities, pageSizeCap: 2)
        let cache = cache()

        _ = try await run(rides: rides, cache: cache)

        // The second page is runs 2 and 3 (2 is the overlap); the third reaches ride 4.
        #expect(rides.requests.count == 4)
        #expect(cache.snapshot.rides.keys.sorted() == ["1", "4"])
    }

    @Test func `a completed sync removes the bikes and rides it didn't see`() async throws {
        var earlier = StravaSnapshot.empty
        earlier.saveBikes([.fixture(gearID: "sold")], seenBy: ago(2 * hour))
        earlier.saveRides([.fixture(id: "deleted")], seenBy: ago(2 * hour), resumeBefore: ago(hour))
        earlier.completeSync(startedAt: ago(2 * hour))
        let cache = cache(earlier)

        _ = try await run(rides: rideSource(rides(1)), cache: cache)

        #expect(cache.snapshot.bikes.keys.sorted() == ["b1"])
        #expect(cache.snapshot.rides.keys.sorted() == ["1"])
    }

    @Test func `data no sync has seen for 7 days is purged first, even when the sync pauses`() async throws {
        // "stale" was last seen by a sync that completed 8 days ago; "recent" by one 2 days ago
        // that never completed, so neither is removed before the run.
        var earlier = StravaSnapshot.empty
        earlier.saveRides([.fixture(id: "stale")], seenBy: ago(8 * day), resumeBefore: ago(8 * day))
        earlier.completeSync(startedAt: ago(8 * day))
        earlier.saveRides([.fixture(id: "recent")], seenBy: ago(2 * day), resumeBefore: ago(2 * day))
        let cache = cache(earlier)
        try #require(cache.snapshot.rides.keys.sorted() == ["recent", "stale"])

        let outcome = try await run(bikes: FakeBikeSource(failingWith: .offline), rides: rideSource([]), cache: cache)

        #expect(outcome == .paused(.offline))
        #expect(cache.calls.first == .purge)
        #expect(cache.snapshot.rides.keys.sorted() == ["recent"])
    }

    @Test func `bikes sharing a gear ID are reconciled first, even when the sync pauses`() async throws {
        let winner = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let loser = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
        let bikeRepository = FakeBikeRepository(
            bikes: [Bike(id: loser, gearID: "b1", name: "Named"), Bike(id: winner, gearID: "b1", name: nil)],
            failures: [:],
        )

        let outcome = try await run(
            bikes: FakeBikeSource(failingWith: .offline),
            rides: rideSource([]),
            cache: cache(),
            bikeRepository: bikeRepository,
        )

        #expect(outcome == .paused(.offline))
        #expect(bikeRepository.calls == [.bikes, .merge])
        #expect(bikeRepository.storedBikes == [Bike(id: winner, gearID: "b1", name: "Named")])
    }

    @Test func `a failed reconciliation stops the sync before Strava is asked`() async {
        let failure = RepositoryError.unreadableRecord(detail: "BikeRecord without a uuid")
        let rides = rideSource(rides(1))
        let cache = cache()

        await #expect(throws: SyncError.repository(failure)) {
            try await run(
                rides: rides,
                cache: cache,
                bikeRepository: FakeBikeRepository(bikes: [], failures: [.bikes: failure]),
            )
        }
        #expect(rides.requests.isEmpty)
        #expect(cache.snapshot.bikes.isEmpty)
    }

    @Test func `an interrupted sync under 24 hours old resumes from its cursor without fetching bikes`() async throws {
        let startedAt = ago(23 * hour)
        var interrupted = StravaSnapshot.empty
        interrupted.saveBikes([.fixture(gearID: "b1")], seenBy: startedAt)
        interrupted.saveRides(rides(2), seenBy: startedAt, resumeBefore: start(2).addingTimeInterval(1))
        let bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1")])
        let rides = rideSource(rides(4))
        let cache = cache(interrupted)

        let outcome = try await run(bikes: bikes, rides: rides, cache: cache)

        #expect(outcome == .completed(startedAt: startedAt))
        #expect(bikes.callCount == 0)
        #expect(rides.requests.first?.before == start(2).addingTimeInterval(1))
        #expect(cache.snapshot.rides.keys.sorted() == ["1", "2", "3", "4"])
        #expect(cache.snapshot.bikes.keys.sorted() == ["b1"])
        #expect(cache.snapshot.state == SyncState(lastCompletedSync: startedAt, inProgress: nil))
    }

    @Test func `a sync interrupted before its first page resumes from the newest ride, not the bikes`() async throws {
        let startedAt = ago(hour)
        var interrupted = StravaSnapshot.empty
        interrupted.saveBikes([.fixture(gearID: "b1")], seenBy: startedAt)
        let bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1")])
        let rides = rideSource(rides(2))

        let outcome = try await run(bikes: bikes, rides: rides, cache: cache(interrupted))

        #expect(outcome == .completed(startedAt: startedAt))
        #expect(bikes.callCount == 0)
        #expect(rides.requests.first?.before == nil)
    }

    @Test func `an interrupted sync 24 hours old starts again`() async throws {
        var interrupted = StravaSnapshot.empty
        interrupted.saveRides(rides(2), seenBy: ago(24 * hour), resumeBefore: start(2).addingTimeInterval(1))
        let bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1")])
        let rides = rideSource(rides(4))

        let outcome = try await run(bikes: bikes, rides: rides, cache: cache(interrupted))

        #expect(outcome == .completed(startedAt: now))
        #expect(bikes.callCount == 1)
        #expect(rides.requests.first?.before == nil)
    }

    @Test(arguments: [
        SourceError.rateLimited(resetsAt: now.addingTimeInterval(hour)),
        .offline,
        .unavailable(detail: "GET /athlete/activities: 503"),
    ])
    func `a failure that can resume pauses the sync with its saved pages kept`(error: SourceError) async throws {
        let cache = cache()

        let outcome = try await run(
            rides: rideSource(rides(3), pageSizeCap: 1, interruptions: [2: .fail(error)]),
            cache: cache,
        )

        #expect(outcome == .paused(error))
        #expect(cache.snapshot.rides.keys.sorted() == ["1"])
        #expect(cache.snapshot.state.inProgress == .init(startedAt: now, resumeBefore: start(1).addingTimeInterval(1)))
    }

    @Test(arguments: [SourceError.notConnected, .unreadableResponse(detail: "GET /athlete/activities: bad JSON")])
    func `a failure that would happen again is thrown`(error: SourceError) async {
        let cache = cache()

        await #expect(throws: SyncError.source(error)) {
            try await run(rides: rideSource(rides(1), interruptions: [1: .fail(error)]), cache: cache)
        }
        #expect(cache.snapshot.rides.isEmpty)
    }

    @Test func `refused tokens delete the cache before the error is thrown`() async {
        var earlier = StravaSnapshot.empty
        earlier.saveRides(rides(1), seenBy: ago(hour), resumeBefore: ago(hour))
        earlier.completeSync(startedAt: ago(hour))
        let cache = cache(earlier)

        await #expect(throws: SyncError.source(.authorizationRejected)) {
            try await run(rides: rideSource(rides(1), interruptions: [1: .fail(.authorizationRejected)]), cache: cache)
        }
        #expect(cache.snapshot == .empty)
        #expect(cache.calls.last == .deleteAll)
    }

    @Test func `refused tokens with a cache that can't be deleted throw the store failure`() async {
        let failure = RepositoryError.storeFailed(detail: "NSCocoaErrorDomain 513")
        let cache = cache(failures: [.deleteAll: failure])

        await #expect(throws: SyncError.repository(failure)) {
            try await run(rides: rideSource(rides(1), interruptions: [1: .fail(.authorizationRejected)]), cache: cache)
        }
    }

    @Test func `a cancelled port call is passed on as a source error`() async {
        await #expect(throws: SyncError.source(.cancelled)) {
            try await run(rides: rideSource(rides(1), interruptions: [1: .fail(.cancelled)]), cache: cache())
        }
    }

    @Test func `cancelling stops the sync between pages with the page saved`() async {
        let rides = rideSource(rides(3), pageSizeCap: 1, interruptions: [1: .cancelCaller])
        let cache = cache()
        let sync = SyncStrava(bikes: someBikes(), rides: rides, cache: cache, bikeRepository: noAppBikes())

        // Its own task, so only the sync is cancelled. The closure doesn't throw (ADR-0011).
        let result = await Task { () -> Result<SyncOutcome, SyncError> in
            do throws(SyncError) {
                return try await .success(sync.run(now: now, progress: { _ in }))
            } catch {
                return .failure(error)
            }
        }.value

        #expect(result == .failure(.cancelled))
        #expect(rides.requests.count == 1)
        #expect(cache.snapshot.rides.keys.sorted() == ["1"])
    }

    @Test func `a page not sorted newest first stops the sync before it is saved`() async {
        let cache = cache()
        let unsorted = SourceError.unreadableResponse(detail: "GET /athlete/activities: not sorted newest first")

        await #expect(throws: SyncError.source(unsorted)) {
            try await run(rides: rideSource(rides(2).reversed()), cache: cache)
        }
        #expect(!cache.calls.contains(.saveRides))
    }

    @Test func `a store failure is thrown as a repository error`() async {
        let failure = RepositoryError.storeFailed(detail: "NSCocoaErrorDomain 640")

        await #expect(throws: SyncError.repository(failure)) {
            try await run(rides: rideSource(rides(1)), cache: cache(failures: [.saveRides: failure]))
        }
    }

    @Test func `progress reports the distinct rides saved after each page`() async throws {
        // Pages [1, 2], [2, 3] and the ending [3]: each re-fetches the previous page's last second.
        let recorder = ProgressRecorder()
        let sync = SyncStrava(
            bikes: someBikes(),
            rides: rideSource(rides(3), pageSizeCap: 2),
            cache: cache(),
            bikeRepository: noAppBikes(),
        )

        _ = try await sync.run(now: now, progress: { await recorder.record($0) })

        #expect(await recorder.counts == [2, 3, 3])
    }

    @Test func `a resumed sync's progress counts the rides it saved before the interruption`() async throws {
        // Rides 1 and 2 were saved by the interrupted sync; "older" by the one before it, which doesn't count.
        let startedAt = ago(hour)
        var interrupted = StravaSnapshot.empty
        interrupted.saveRides([.fixture(id: "older")], seenBy: ago(2 * day), resumeBefore: ago(2 * day))
        interrupted.completeSync(startedAt: ago(2 * day))
        interrupted.saveRides(rides(2), seenBy: startedAt, resumeBefore: start(2).addingTimeInterval(1))
        let recorder = ProgressRecorder()
        let sync = SyncStrava(
            bikes: someBikes(),
            rides: rideSource(rides(4)),
            cache: cache(interrupted),
            bikeRepository: noAppBikes(),
        )

        _ = try await sync.run(now: now, progress: { await recorder.record($0) })

        // Pages [2, 3, 4] and the ending [4].
        #expect(await recorder.counts == [4, 4])
    }
}
