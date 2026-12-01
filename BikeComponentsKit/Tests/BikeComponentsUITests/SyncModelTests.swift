import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Synchronization
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)
private let hour: TimeInterval = 3600

private func ago(_ seconds: TimeInterval) -> Date {
    now.addingTimeInterval(-seconds)
}

/// `count` rides numbered from 1, a minute apart, newest first.
private func someRides(_ count: Int) -> [StravaActivity] {
    (1 ... count).map { .fixture(id: "\($0)", start: ago(60 * Double($0))) }
}

/// A cache whose last sync completed `age` ago.
private func cache(lastSynced age: TimeInterval) -> FakeStravaCache {
    var snapshot = StravaSnapshot.empty
    snapshot.completeSync(startedAt: ago(age))
    return FakeStravaCache(snapshot: snapshot, failures: [:])
}

/// The model's current date, which a test moves.
private final class Clock {
    var date = now
}

/// Records each wait and returns at once (ADR-0012).
private final class RecordingSleep: Sendable {
    private let recorded = Mutex<[Duration]>([])

    var durations: [Duration] {
        recorded.withLock { $0 }
    }

    func sleep(_ duration: Duration) async throws {
        recorded.withLock { $0.append(duration) }
    }
}

/// Holds the model for a sleep that has to reach it, built before the model is.
private final class ModelBox {
    var model: SyncModel?
}

/// Counts the waits a test's sleep is asked for.
private final class WaitCounter {
    private(set) var count = 0

    /// Counts this wait and returns its number, from 1.
    func next() -> Int {
        count += 1
        return count
    }
}

/// Requests a test makes while the model is busy, and waits for later.
private final class LaterRequests {
    private var tasks: [Task<Void, Never>] = []

    /// Becomes active and asks to sync twice, each in its own task, and lets each reach the
    /// model before returning.
    func make(on model: SyncModel) async {
        tasks.append(Task { await model.appBecameActive() })
        tasks.append(Task { await model.syncNow() })
        tasks.append(Task { await model.syncNow() })
        await Task.yield()
    }

    func finished() async {
        for task in tasks {
            await task.value
        }
    }
}

/// The fakes behind one model, new for each test (ADR-0012).
private struct Fakes {
    var connection = FakeSourceConnection(status: .connected, failures: [:])
    var bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1")])
    var rides = FakeRideSource(activities: someRides(3), pageSizeCap: nil, interruptions: [:])
    var cache = FakeStravaCache(snapshot: .empty, failures: [:])

    func model(
        clock: Clock = Clock(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
            Issue.record("Unexpected wait of \(duration)")
        },
    ) -> SyncModel {
        SyncModel(
            connection: connection,
            bikes: bikes,
            rides: rides,
            cache: cache,
            now: { clock.date },
            sleep: sleep,
        )
    }

    /// Rides that answer `429` resetting at `reset` on the first request, then page normally.
    static func rateLimitedRides(resettingAt reset: Date) -> FakeRideSource {
        FakeRideSource(
            activities: someRides(3),
            pageSizeCap: nil,
            interruptions: [1: .fail(.rateLimited(resetsAt: reset))],
        )
    }

    /// Every saved page and the completed sync, as `savedChanges` counts them.
    var savedChanges: Int {
        cache.calls.filter { $0 == .saveRides || $0 == .completeSync }.count
    }
}

struct `Sync model` {
    @Test func `a device that never synced syncs when it becomes active`() async {
        let fakes = Fakes()
        let model = fakes.model()

        await model.appBecameActive()

        #expect(model.lastCompletedSync == now)
        #expect(model.activity == .idle)
        #expect(model.failure == nil)
        #expect(fakes.cache.snapshot.rides.count == 3)
        #expect(model.savedChanges == fakes.savedChanges)
        #expect(model.savedChanges > 0)
    }

    @Test(arguments: [ConnectionStatus.notConnected, .needsReconnect])
    func `a device that isn't connected never syncs`(status: ConnectionStatus) async {
        var fakes = Fakes()
        fakes.connection = FakeSourceConnection(status: status, failures: [:])
        let model = fakes.model()

        await model.appBecameActive()
        await model.syncNow()

        #expect(fakes.bikes.callCount == 0)
        #expect(fakes.rides.requests.isEmpty)
        #expect(model.activity == .idle)
    }

    @Test func `becoming active after a recent sync purges without syncing`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: hour)
        let model = fakes.model()

        await model.appBecameActive()

        #expect(fakes.cache.calls.contains(.purge))
        #expect(fakes.bikes.callCount == 0)
        #expect(model.lastCompletedSync == ago(hour))
        #expect(model.savedChanges == 0)
    }

    @Test func `becoming active a day after the last sync syncs`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: 25 * hour)
        let model = fakes.model()

        await model.appBecameActive()

        #expect(fakes.bikes.callCount == 1)
        #expect(model.lastCompletedSync == now)
    }

    @Test func `sync now syncs after a recent sync`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: hour)
        let model = fakes.model()

        await model.syncNow()

        #expect(fakes.bikes.callCount == 1)
        #expect(model.lastCompletedSync == now)
    }

    @Test func `a failed sync keeps its error until the next sync succeeds`() async {
        var fakes = Fakes()
        let unreadable = SourceError.unreadableResponse(detail: "GET /athlete/activities: invented")
        fakes.rides = FakeRideSource(activities: someRides(3), pageSizeCap: nil, interruptions: [1: .fail(unreadable)])
        let model = fakes.model()

        await model.appBecameActive()
        let failure = model.failure
        await model.syncNow()

        #expect(failure == .source(unreadable))
        #expect(model.failure == nil)
        #expect(model.lastCompletedSync == now)
    }

    @Test func `refused tokens are kept as the failure, and the deleted cache has no last sync`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: 25 * hour)
        fakes.rides = FakeRideSource(
            activities: someRides(3),
            pageSizeCap: nil,
            interruptions: [1: .fail(.authorizationRejected)],
        )
        let model = fakes.model()

        await model.appBecameActive()

        #expect(model.failure == .source(.authorizationRejected))
        #expect(model.lastCompletedSync == nil)
        #expect(model.savedChanges == 1)
        #expect(model.activity == .idle)
    }

    @Test func `a cancelled sync isn't a failure`() async {
        var fakes = Fakes()
        fakes.rides = FakeRideSource(activities: someRides(3), pageSizeCap: nil, interruptions: [1: .cancelCaller])
        let model = fakes.model()

        await model.appBecameActive()

        #expect(model.failure == nil)
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == nil)
    }

    @Test func `an offline sync pauses, and the next trigger resumes it`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: hour)
        fakes.rides = FakeRideSource(activities: someRides(3), pageSizeCap: nil, interruptions: [1: .fail(.offline)])
        let model = fakes.model()

        await model.syncNow()
        let paused = model.activity
        await model.appBecameActive()

        #expect(paused == .paused(.offline, resumesAfter: nil))
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == now)
        #expect(model.failure == nil)
    }

    @Test func `a failed cache read is the failure, without a sync`() async {
        var fakes = Fakes()
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.load: .storeFailed(detail: "Cache read: invented")])
        let model = fakes.model()

        await model.appBecameActive()

        #expect(model.failure == .repository(.storeFailed(detail: "Cache read: invented")))
        #expect(fakes.bikes.callCount == 0)
    }

    @Test func `a failed cache read's failure clears once a read succeeds`() async {
        var fakes = Fakes()
        // Only becoming active purges, so `syncNow` reads the cache without failing; a device
        // that isn't connected then skips the sync, so nothing completes to clear the failure.
        fakes.connection = FakeSourceConnection(status: .notConnected, failures: [:])
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.purge: .storeFailed(detail: "invented")])
        let model = fakes.model()

        await model.appBecameActive()
        let failure = model.failure
        await model.syncNow()

        #expect(failure == .repository(.storeFailed(detail: "invented")))
        #expect(model.failure == nil)
    }

    @Test func `a rate limit that resets within 15 minutes is waited out, then the sync carries on`() async {
        var fakes = Fakes()
        fakes.rides = Fakes.rateLimitedRides(resettingAt: now.addingTimeInterval(600))
        let recording = RecordingSleep()
        let model = fakes.model(sleep: recording.sleep)

        await model.appBecameActive()

        #expect(recording.durations == [.seconds(600)])
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == now)
        #expect(fakes.bikes.callCount == 1)
    }

    @Test func `a later reset pauses until it has passed`() async {
        var fakes = Fakes()
        let reset = now.addingTimeInterval(5 * hour)
        fakes.rides = Fakes.rateLimitedRides(resettingAt: reset)
        let clock = Clock()
        let model = fakes.model(clock: clock)

        await model.appBecameActive()
        let paused = model.activity
        await model.appBecameActive()
        await model.syncNow()
        let requestsBeforeReset = fakes.rides.requests.count
        clock.date = reset.addingTimeInterval(1)
        await model.appBecameActive()

        #expect(paused == .paused(.rateLimited(resetsAt: reset), resumesAfter: reset))
        #expect(requestsBeforeReset == 1)
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == now)
        #expect(fakes.bikes.callCount == 1)
    }

    @Test func `leaving the foreground cancels a wait, which pauses until the reset`() async {
        var fakes = Fakes()
        let reset = now.addingTimeInterval(600)
        fakes.rides = Fakes.rateLimitedRides(resettingAt: reset)
        let box = ModelBox()
        let model = fakes.model(sleep: { _ in
            await box.model?.appLeftForeground()
            try Task.checkCancellation()
        })
        box.model = model

        await model.appBecameActive()

        #expect(model.activity == .paused(.rateLimited(resetsAt: reset), resumesAfter: reset))
        #expect(fakes.rides.requests.count == 1)
        #expect(model.failure == nil)
    }

    @Test func `leaving the foreground as a wait ends still pauses until the reset`() async {
        var fakes = Fakes()
        let reset = now.addingTimeInterval(600)
        fakes.rides = Fakes.rateLimitedRides(resettingAt: reset)
        let box = ModelBox()
        // The wait is over, but the cancel lands before the sync carries on.
        let model = fakes.model(sleep: { _ in await box.model?.appLeftForeground() })
        box.model = model

        await model.appBecameActive()

        #expect(model.activity == .paused(.rateLimited(resetsAt: reset), resumesAfter: reset))
        #expect(fakes.rides.requests.count == 1)
    }

    @Test func `becoming active again before a near reset waits again, then carries on`() async {
        var fakes = Fakes()
        let reset = now.addingTimeInterval(600)
        fakes.rides = Fakes.rateLimitedRides(resettingAt: reset)
        let box = ModelBox()
        let waits = WaitCounter()
        // The first wait is cancelled by leaving the foreground; the second runs out.
        let model = fakes.model(sleep: { _ in
            if await waits.next() == 1 {
                await box.model?.appLeftForeground()
                try Task.checkCancellation()
            }
        })
        box.model = model

        await model.appBecameActive()
        let paused = model.activity
        await model.appBecameActive()

        #expect(paused == .paused(.rateLimited(resetsAt: reset), resumesAfter: reset))
        #expect(waits.count == 2)
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == now)
    }

    @Test func `requests during a sync wait for it, then run once, combined`() async {
        var fakes = Fakes()
        fakes.rides = Fakes.rateLimitedRides(resettingAt: now.addingTimeInterval(600))
        let box = ModelBox()
        let later = LaterRequests()
        let model = fakes.model(sleep: { _ in
            guard let model = await box.model else { return }
            await later.make(on: model)
        })
        box.model = model

        await model.appBecameActive()
        let bikeReadsByFirstSync = fakes.bikes.callCount
        await later.finished()

        // The first sync read the bikes once; the three later requests combined into one
        // `syncNow` run after it, which read them again.
        #expect(bikeReadsByFirstSync == 1)
        #expect(fakes.bikes.callCount == 2)
        // Pins that the requests arrived during the wait: the first run purges three times (on
        // becoming active, then in each `SyncStrava` run around the wait) and the combined run
        // once. Had they arrived after it, `appBecameActive()` would have run alone, a fifth.
        #expect(fakes.cache.calls.filter { $0 == .purge }.count == 4)
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == now)
    }
}
