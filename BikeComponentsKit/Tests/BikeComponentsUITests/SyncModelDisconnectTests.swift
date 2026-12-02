import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

/// Rides paged two at a time, so a sync takes three requests; `hook` runs on the second.
private func rides(hookOnSecondRequest hook: @escaping @Sendable () async -> Void) -> FakeRideSource {
    FakeRideSource(activities: someRides(3), pageSizeCap: 2, interruptions: [2: .run(hook)])
}

/// The cache calls after the last `deleteAll`, the disconnect's.
private func callsAfterDeletion(_ cache: FakeStravaCache) -> ArraySlice<FakeStravaCache.Method> {
    let calls = cache.calls
    guard let deletion = calls.lastIndex(of: .deleteAll) else { return calls[...] }
    return calls[calls.index(after: deletion)...]
}

struct `Sync model disconnecting` {
    @Test func `a disconnect revokes, then deletes Strava data, unlinks the bikes and deletes the tokens`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: hour)
        fakes.bikeRepository = FakeBikeRepository(
            bikes: [Bike(id: UUID(), gearID: "b1", name: "Gravel Machine")],
            failures: [:],
        )
        let model = fakes.model()
        await model.appBecameActive()
        let changesBefore = model.savedChanges

        let result = await model.disconnect()
        await model.syncNow()

        #expect(result == .success(.revoked))
        #expect(fakes.connection.calls == [.revoke, .deleteTokens])
        #expect(fakes.cache.snapshot == .empty)
        #expect(fakes.bikeRepository.storedBikes.map(\.gearID) == [nil])
        #expect(fakes.bikeRepository.storedBikes.map(\.name) == ["Gravel Machine"])
        #expect(model.lastCompletedSync == nil)
        #expect(model.savedChanges == changesBefore + 1)
        #expect(fakes.bikes.callCount == 0)
    }

    @Test func `a failed revoke still deletes this device's data`() async {
        var fakes = Fakes()
        fakes.connection = FakeSourceConnection(status: .connected, failures: [.revoke: .offline])
        let model = fakes.model()

        let result = await model.disconnect()

        #expect(result == .success(.revokeFailed(.offline)))
        #expect(!fakes.connection.hasTokens)
        #expect(fakes.cache.snapshot == .empty)
    }

    @Test func `a failed deletion keeps the tokens, so the disconnect can run again`() async {
        var fakes = Fakes()
        let failed = RepositoryError.storeFailed(detail: "Cache delete: invented")
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.deleteAll: failed])
        let model = fakes.model()

        let result = await model.disconnect()

        #expect(result == .failure(.repository(failed)))
        #expect(fakes.connection.hasTokens)
        #expect(model.activity == .idle)
    }

    @Test func `a disconnect whose deletion fails keeps a pause, so its reset still holds`() async {
        var fakes = Fakes()
        let reset = now.addingTimeInterval(5 * hour)
        let failed = RepositoryError.storeFailed(detail: "Cache delete: invented")
        fakes.rides = Fakes.rateLimitedRides(resettingAt: reset)
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.deleteAll: failed])
        let model = fakes.model()
        await model.appBecameActive()

        let result = await model.disconnect()
        await model.syncNow()

        #expect(result == .failure(.repository(failed)))
        #expect(model.activity == .paused(.rateLimited(resetsAt: reset), resumesAfter: reset))
        #expect(fakes.rides.requests.count == 1)
    }

    @Test func `a disconnect whose unlink fails keeps the tokens and drops the pause of the deleted cache`() async {
        var fakes = Fakes()
        let reset = now.addingTimeInterval(5 * hour)
        let failed = RepositoryError.storeFailed(detail: "Store save (unlinkAll): invented")
        fakes.rides = Fakes.rateLimitedRides(resettingAt: reset)
        fakes.bikeRepository = FakeBikeRepository(bikes: [], failures: [.unlinkAll: failed])
        let model = fakes.model()
        await model.appBecameActive()

        let result = await model.disconnect()

        #expect(result == .failure(.unlink(failed)))
        #expect(fakes.connection.hasTokens)
        #expect(fakes.cache.snapshot == .empty)
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == nil)
    }

    @Test func `the cache read after a disconnect clears an earlier read's failure`() async {
        var fakes = Fakes()
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [
            .purge: .storeFailed(detail: "Cache read: invented"),
            .deleteAll: .storeFailed(detail: "Cache delete: invented"),
        ])
        let model = fakes.model()
        await model.appBecameActive()
        let failure = model.failure

        _ = await model.disconnect()

        #expect(failure == .repository(.storeFailed(detail: "Cache read: invented")))
        #expect(model.failure == nil)
    }

    @Test func `a disconnect during a sync stops it, then runs`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.disconnect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.disconnects == [.success(.revoked)])
        // The sync stopped after the page it was reading, before a third request.
        #expect(fakes.rides.requests.count == 2)
        #expect(fakes.connection.calls == [.revoke, .deleteTokens])
        #expect(fakes.cache.snapshot == .empty)
        #expect(model.failure == nil)
        #expect(model.activity == .idle)
        #expect(model.lastCompletedSync == nil)
    }

    @Test func `a disconnect drops the syncs waiting, and those asked for until it ends`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.syncNow, .disconnect, .becomeActive], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.disconnects == [.success(.revoked)])
        #expect(fakes.bikes.callCount == 1)
        // Only the disconnect's own read of the emptied cache: no sync ran after it.
        #expect(callsAfterDeletion(fakes.cache) == [.load])
    }

    @Test func `disconnects asked for together run once`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.disconnect, .disconnect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.disconnects == [.success(.revoked), .success(.revoked)])
        #expect(fakes.connection.calls == [.revoke, .deleteTokens])
    }

    @Test func `while a disconnect runs, another joins it and a sync is dropped`() async {
        let fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.connection.whileRevoking {
            guard let model = await box.model else { return }
            await later.make([.disconnect, .syncNow], on: model)
        }
        let model = fakes.model()
        box.model = model

        let result = await model.disconnect()
        await later.finished()

        #expect(result == .success(.revoked))
        #expect(later.disconnects == [result])
        #expect(fakes.connection.calls == [.revoke, .deleteTokens])
        #expect(callsAfterDeletion(fakes.cache) == [.load])
    }

    @Test func `a disconnect during a rate-limit wait cancels the wait, then runs`() async {
        var fakes = Fakes()
        fakes.rides = Fakes.rateLimitedRides(resettingAt: now.addingTimeInterval(600))
        let box = ModelBox()
        let later = LaterRequests()
        let waits = WaitCounter()
        let model = fakes.model(sleep: { _ in
            _ = await waits.next()
            guard let model = await box.model else { return }
            await later.make([.disconnect], on: model)
        })
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.disconnects == [.success(.revoked)])
        #expect(waits.count == 1)
        #expect(fakes.rides.requests.count == 1)
        #expect(model.activity == .idle)
        #expect(fakes.cache.snapshot == .empty)
    }
}
