import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

/// A cache holding `bikes`, from a sync that completed `age` ago.
private func cache(bikes: [StravaBike], lastSynced age: TimeInterval) -> FakeStravaCache {
    var snapshot = StravaSnapshot.empty
    snapshot.saveBikes(bikes, seenBy: ago(age))
    snapshot.completeSync(startedAt: ago(age))
    return FakeStravaCache(snapshot: snapshot, failures: [:])
}

private func model(_ fakes: Fakes) -> StravaModel {
    let syncModel = fakes.model()
    return StravaModel(
        connection: fakes.connection,
        cache: fakes.cache,
        syncModel: syncModel,
        now: { now },
        makeConnectModel: { ConnectStravaModel(connection: fakes.connection, syncModel: syncModel) },
    )
}

struct `Strava screen` {
    @Test func `loading shows the connection and the cached bikes, the primary bike first`() async {
        var fakes = Fakes()
        let primary = StravaBike.fixture(gearID: "b2", name: "Road", isPrimary: true)
        let gravel = StravaBike.fixture(gearID: "b1", name: "Gravel", isPrimary: false)
        let commuter = StravaBike.fixture(gearID: "b3", name: "Commuter", isPrimary: false)
        fakes.cache = cache(bikes: [gravel, primary, commuter], lastSynced: hour)
        let model = model(fakes)

        await model.load()

        #expect(model.status == .connected)
        #expect(model.bikes == .shown([primary, commuter, gravel]))
    }

    @Test(arguments: [48.0 * 3600, 72.0 * 3600])
    func `bikes from a sync 48 hours old or older aren't shown`(age: TimeInterval) async {
        var fakes = Fakes()
        fakes.cache = cache(bikes: [.fixture()], lastSynced: age)
        let model = model(fakes)

        await model.load()

        #expect(model.bikes == .syncNeeded)
    }

    @Test func `a device that never synced needs a sync`() async {
        var fakes = Fakes()
        fakes.connection = FakeSourceConnection(status: .notConnected, failures: [:])
        let model = model(fakes)

        await model.load()

        #expect(model.status == .notConnected)
        #expect(model.bikes == .syncNeeded)
    }

    @Test func `a cache that can't be read fails the load`() async {
        var fakes = Fakes()
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.load: .storeFailed(detail: "Cache read: X 1")])
        let model = model(fakes)

        await model.load()

        #expect(model.bikes == .failed(.storeFailed(detail: "Cache read: X 1")))
    }

    @Test func `connecting presents the connect sheet`() {
        let model = model(Fakes())

        model.showConnect()

        #expect(model.sheet == .connect)
    }

    @Test func `a disconnect keeps its outcome for the confirmation and reloads`() async {
        var fakes = Fakes()
        fakes.cache = cache(bikes: [.fixture()], lastSynced: hour)
        let model = model(fakes)
        await model.load()

        await model.disconnect()

        #expect(model.disconnectResult == .success(.revoked))
        #expect(model.status == .notConnected)
        #expect(model.bikes == .syncNeeded)
        model.dismissDisconnectResult()
        #expect(model.disconnectResult == nil)
    }

    @Test func `a failed disconnect keeps its error for the alert`() async {
        var fakes = Fakes()
        let failure = RepositoryError.storeFailed(detail: "Cache delete: X 1")
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.deleteAll: failure])
        let model = model(fakes)

        await model.disconnect()

        #expect(model.disconnectResult == .failure(.repository(failure)))
    }
}
