import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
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

/// The fakes behind one model, new for each test (ADR-0012).
private struct Fakes {
    var connection = FakeSourceConnection(status: .connected, failures: [:])
    var bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1")])
    var rides = FakeRideSource(activities: someRides(3), pageSizeCap: nil, interruptions: [:])
    var cache = FakeStravaCache(snapshot: .empty, failures: [:])

    func model(sleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
        Issue.record("Unexpected wait of \(duration)")
    }) -> SyncModel {
        SyncModel(
            connection: connection,
            bikes: bikes,
            rides: rides,
            cache: cache,
            now: { now },
            sleep: sleep,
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
}
