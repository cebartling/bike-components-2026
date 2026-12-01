import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

/// Rides paged two at a time, so a sync takes three requests; `hook` runs on the second.
private func rides(hookOnSecondRequest hook: @escaping @Sendable () async -> Void) -> FakeRideSource {
    FakeRideSource(activities: someRides(3), pageSizeCap: 2, interruptions: [2: .run(hook)])
}

struct `Sync model connecting` {
    @Test func `a connect saves the tokens, then a sync follows`() async {
        var fakes = Fakes()
        fakes.connection = FakeSourceConnection(status: .notConnected, failures: [:])
        // A recent sync, so becoming active alone wouldn't sync.
        fakes.cache = cache(lastSynced: hour)
        let model = fakes.model()

        let outcome = await model.connect(callback: callback, request: FakeSourceConnection.request)
        // Returns once the sync the connect asked for has run.
        await model.appBecameActive()

        #expect(outcome == .connected)
        #expect(fakes.connection.calls == [.connect])
        #expect(await fakes.connection.status() == .connected)
        #expect(fakes.bikes.callCount == 1)
        #expect(model.lastCompletedSync == now)
    }

    @Test func `a refused connect asks for no sync`() async {
        var fakes = Fakes()
        fakes.connection = FakeSourceConnection(status: .notConnected, failures: [.connect: .missingScopes])
        let model = fakes.model()

        let outcome = await model.connect(callback: callback, request: FakeSourceConnection.request)

        #expect(outcome == .failed(.missingScopes))
        #expect(fakes.bikes.callCount == 0)
        #expect(model.activity == .idle)
    }

    @Test(arguments: [SourceError.authorizationRejected, .notConnected])
    func `connecting again clears a failure that said the tokens were refused or gone`(error: SourceError) async {
        var fakes = Fakes()
        fakes.rides = FakeRideSource(
            activities: someRides(3),
            pageSizeCap: nil,
            // The syncs after the connect pause, which leaves `failure` as it was.
            interruptions: [1: .fail(error), 2: .fail(.offline), 3: .fail(.offline)],
        )
        let model = fakes.model()
        await model.appBecameActive()
        #expect(model.failure == .source(error))

        let outcome = await model.connect(callback: callback, request: FakeSourceConnection.request)
        // Returns once the sync the connect asked for has run (or a resume after it).
        await model.syncNow()

        #expect(outcome == .connected)
        #expect(model.failure == nil)
    }

    @Test func `a connect during a sync runs after it, and asks for another`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.connect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()
        // Returns once the sync the connect asked for has run.
        await model.appBecameActive()

        #expect(later.connects == [.connected])
        #expect(fakes.connection.calls == [.connect])
        #expect(fakes.bikes.callCount == 2)
    }

    @Test func `connects waiting behind a sync each run, then one sync follows`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.connect, .connect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()
        // Returns once the sync the connects asked for has run.
        await model.appBecameActive()

        #expect(later.connects == [.connected, .connected])
        #expect(fakes.connection.calls == [.connect, .connect])
        // The first sync, then one for both connects.
        #expect(fakes.bikes.callCount == 2)
    }

    @Test func `a connect's sync joins a check on becoming active, and syncs as asked for`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.becomeActive, .connect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.connects == [.connected])
        // The first sync completed just now, so becoming active alone wouldn't sync: the one sync
        // after it is the connect's, combined with the check.
        #expect(fakes.bikes.callCount == 2)
    }

    @Test func `a connect asked for during a disconnect is dropped`() async {
        let fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.connection.whileRevoking {
            guard let model = await box.model else { return }
            await later.make([.connect], on: model)
        }
        let model = fakes.model()
        box.model = model

        let result = await model.disconnect()
        await later.finished()

        #expect(result == .success(.revoked))
        #expect(later.connects == [.dropped])
        #expect(fakes.connection.calls == [.revoke, .deleteTokens])
    }

    @Test func `a disconnect asked for during a connect runs after it, and drops its sync`() async {
        var fakes = Fakes()
        fakes.connection = FakeSourceConnection(status: .notConnected, failures: [:])
        // The deletion fails, so the tokens the connect saved stay: a sync would run if asked for.
        let failed = RepositoryError.storeFailed(detail: "Cache delete: invented")
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.deleteAll: failed])
        let box = ModelBox()
        let later = LaterRequests()
        fakes.connection.whileConnecting {
            guard let model = await box.model else { return }
            await later.make([.disconnect], on: model)
        }
        let model = fakes.model()
        box.model = model

        let outcome = await model.connect(callback: callback, request: FakeSourceConnection.request)
        await later.finished()
        await model.syncNow()

        #expect(outcome == .connected)
        #expect(later.disconnects == [.failure(.repository(failed))])
        #expect(fakes.connection.calls == [.connect, .revoke])
        // Only the `syncNow()` above synced: the connect's own sync was dropped.
        #expect(fakes.bikes.callCount == 1)
    }

    @Test func `a disconnect drops a connect waiting behind a sync`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.connect, .disconnect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.connects == [.dropped])
        #expect(later.disconnects == [.success(.revoked)])
        #expect(fakes.connection.calls == [.revoke, .deleteTokens])
    }
}
