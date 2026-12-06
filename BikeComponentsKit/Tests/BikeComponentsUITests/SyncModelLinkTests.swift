import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

/// A cache holding `bikes` from a sync that completed an hour ago, so the link list offers them.
private func cache(holding bikes: [StravaBike]) -> FakeStravaCache {
    var snapshot = StravaSnapshot.empty
    snapshot.saveBikes(bikes, seenBy: ago(hour))
    snapshot.completeSync(startedAt: ago(hour))
    return FakeStravaCache(snapshot: snapshot, failures: [:])
}

/// Rides paged two at a time, so a sync takes three requests; `hook` runs on the second.
private func rides(hookOnSecondRequest hook: @escaping @Sendable () async -> Void) -> FakeRideSource {
    FakeRideSource(activities: someRides(3), pageSizeCap: 2, interruptions: [2: .run(hook)])
}

/// The bike repository's calls when the connection last connected.
private final class RepositoryCallsSeen {
    private(set) var calls: [FakeBikeRepository.Method]?

    func note(_ calls: [FakeBikeRepository.Method]) {
        self.calls = calls
    }
}

struct `Sync model linking` {
    @Test func `a link to a new bike inserts it, and screens reload`() async {
        var fakes = Fakes()
        fakes.cache = cache(holding: [.fixture(gearID: "b1")])
        let model = fakes.model()

        let outcome = await model.link(.fixture(gearID: "b1"), as: .newBike(name: "Commuter"))

        #expect(outcome == .linked)
        #expect(fakes.bikeRepository.storedBikes.map(\.gearID) == ["b1"])
        #expect(fakes.bikeRepository.storedBikes.map(\.name) == ["Commuter"])
        #expect(model.savedChanges == 1)
    }

    @Test func `a link to an unlinked bike keeps its name`() async {
        var fakes = Fakes()
        fakes.cache = cache(holding: [.fixture(gearID: "b1")])
        let id = UUID()
        fakes.bikeRepository = FakeBikeRepository(bikes: [Bike(id: id, gearID: nil, name: "Old")], failures: [:])
        let model = fakes.model()

        let outcome = await model.link(.fixture(gearID: "b1"), as: .existingBike(id))

        #expect(outcome == .linked)
        #expect(fakes.bikeRepository.storedBikes == [Bike(id: id, gearID: "b1", name: "Old")])
        #expect(model.savedChanges == 1)
    }

    @Test func `a link to a bike that is gone saves nothing`() async {
        var fakes = Fakes()
        fakes.cache = cache(holding: [.fixture(gearID: "b1")])
        let model = fakes.model()

        let outcome = await model.link(.fixture(gearID: "b1"), as: .existingBike(UUID()))

        #expect(outcome == .gone)
        #expect(fakes.bikeRepository.storedBikes.isEmpty)
        #expect(model.savedChanges == 0)
    }

    @Test func `a link to a bike linked since saves nothing`() async {
        var fakes = Fakes()
        fakes.cache = cache(holding: [.fixture(gearID: "b1"), .fixture(gearID: "b2")])
        let id = UUID()
        fakes.bikeRepository = FakeBikeRepository(bikes: [Bike(id: id, gearID: "b2", name: nil)], failures: [:])
        let model = fakes.model()

        let outcome = await model.link(.fixture(gearID: "b1"), as: .existingBike(id))

        #expect(outcome == .alreadyLinked)
        #expect(fakes.bikeRepository.storedBikes == [Bike(id: id, gearID: "b2", name: nil)])
        #expect(model.savedChanges == 0)
    }

    @Test func `a link the link list no longer offers saves nothing`() async {
        let fakes = Fakes()
        let model = fakes.model()

        let outcome = await model.link(.fixture(gearID: "b1"), as: .newBike(name: nil))

        #expect(outcome == .notOffered)
        #expect(fakes.bikeRepository.storedBikes.isEmpty)
        #expect(model.savedChanges == 0)
    }

    @Test func `a failed link is the caller's to show, not a sync failure`() async {
        var fakes = Fakes()
        fakes.cache = cache(holding: [.fixture(gearID: "b1")])
        let failed = RepositoryError.storeFailed(detail: "Bike insert: invented")
        fakes.bikeRepository = FakeBikeRepository(bikes: [], failures: [.insert: failed])
        let model = fakes.model()

        let outcome = await model.link(.fixture(gearID: "b1"), as: .newBike(name: nil))

        #expect(outcome == .failed(failed))
        #expect(model.failure == nil)
        #expect(model.savedChanges == 0)
    }

    @Test func `a link during a sync runs after it`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.link(.fixture(gearID: "b1"), target: .newBike(name: nil))], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        // Strava's bike is offered only once the sync has completed.
        #expect(later.links == [.linked])
        #expect(fakes.cache.calls.suffix(2) == [.completeSync, .load])
        #expect(fakes.bikeRepository.storedBikes.map(\.gearID) == ["b1"])
        #expect(model.savedChanges == fakes.savedChanges + 1)
    }

    @Test func `links waiting behind a sync each run`() async {
        var fakes = Fakes()
        fakes.bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1"), .fixture(gearID: "b2")])
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([
                .link(.fixture(gearID: "b1"), target: .newBike(name: "First")),
                .link(.fixture(gearID: "b2"), target: .newBike(name: "Second")),
            ], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.links == [.linked, .linked])
        #expect(fakes.bikeRepository.storedBikes.map(\.gearID) == ["b1", "b2"])
        #expect(fakes.bikeRepository.storedBikes.map(\.name) == ["First", "Second"])
    }

    @Test func `a link waiting with a sync runs before it`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.syncNow, .link(.fixture(gearID: "b1"), target: .newBike(name: nil))], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.links == [.linked])
        #expect(fakes.bikes.callCount == 2)
        // The link's read and insert, then the second sync's reconciliation.
        #expect(fakes.bikeRepository.calls.suffix(3) == [.bikes, .insert, .bikes])
    }

    @Test func `a connect waiting runs before a link waiting`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        let seen = RepositoryCallsSeen()
        let repository = fakes.bikeRepository
        fakes.connection.whileConnecting {
            await seen.note(repository.calls)
        }
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            // Asked in the other order, so only the queue's order puts the connect first.
            await later.make([.link(.fixture(gearID: "b1"), target: .newBike(name: nil)), .connect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()
        // Returns once the sync the connect asked for has run.
        await model.appBecameActive()

        #expect(later.connects == [.connected])
        #expect(later.links == [.linked])
        // The link hadn't inserted its bike when the connect ran.
        #expect(seen.calls.map { $0.contains(.insert) } == false)
    }

    @Test func `a link asked for during a disconnect is dropped`() async {
        let fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.connection.whileRevoking {
            guard let model = await box.model else { return }
            await later.make([.link(.fixture(gearID: "b1"), target: .newBike(name: nil))], on: model)
        }
        let model = fakes.model()
        box.model = model

        let result = await model.disconnect()
        await later.finished()

        #expect(result == .success(.revoked))
        #expect(later.links == [.dropped])
        #expect(fakes.bikeRepository.calls == [.unlinkAll])
    }

    @Test func `a disconnect drops a link waiting behind a sync`() async {
        var fakes = Fakes()
        let box = ModelBox()
        let later = LaterRequests()
        fakes.rides = rides(hookOnSecondRequest: {
            guard let model = await box.model else { return }
            await later.make([.link(.fixture(gearID: "b1"), target: .newBike(name: nil)), .disconnect], on: model)
        })
        let model = fakes.model()
        box.model = model

        await model.appBecameActive()
        await later.finished()

        #expect(later.links == [.dropped])
        #expect(later.disconnects == [.success(.revoked)])
        #expect(!fakes.bikeRepository.calls.contains(.insert))
    }
}
