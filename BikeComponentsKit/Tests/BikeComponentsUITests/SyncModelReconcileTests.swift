import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

/// Bike reconciliation under the sync model's guard (ADR-0009, ADR-0025).
struct `Sync model reconciling` {
    @Test(arguments: [ConnectionStatus.connected, .notConnected, .needsReconnect])
    func `becoming active reconciles bikes, even when no sync is due`(status: ConnectionStatus) async {
        var fakes = Fakes()
        fakes.connection = FakeSourceConnection(status: status, failures: [:])
        fakes.cache = cache(lastSynced: hour)
        fakes.bikeRepository = FakeBikeRepository(bikes: duplicateBikes(), failures: [:])
        let model = fakes.model()

        await model.appBecameActive()

        #expect(fakes.bikeRepository.calls == [.bikes, .merge])
        #expect(fakes.bikeRepository.storedBikes == [
            Bike(id: duplicateBikes()[0].id, gearID: "b1", name: "Named"),
        ])
        #expect(fakes.bikes.callCount == 0)
        #expect(model.failure == nil)
    }

    @Test func `a merge on becoming active counts as a saved change, so screens showing bikes reload`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: hour)
        fakes.bikeRepository = FakeBikeRepository(bikes: duplicateBikes(), failures: [:])
        let model = fakes.model()

        await model.appBecameActive()

        #expect(model.savedChanges == 1)
    }

    @Test func `becoming active with nothing to merge saves no change`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: hour)
        fakes.bikeRepository = FakeBikeRepository(bikes: [duplicateBikes()[0]], failures: [:])
        let model = fakes.model()

        await model.appBecameActive()

        #expect(model.savedChanges == 0)
    }

    @Test func `a failed reconciliation is the failure, without a sync`() async {
        let failure = RepositoryError.unreadableRecord(detail: "BikeRecord without a uuid")
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: 25 * hour)
        fakes.bikeRepository = FakeBikeRepository(bikes: [], failures: [.bikes: failure])
        let model = fakes.model()

        await model.appBecameActive()

        #expect(model.failure == .repository(failure))
        #expect(fakes.bikes.callCount == 0)
    }

    @Test func `a sync asked for reconciles bikes before it syncs`() async {
        var fakes = Fakes()
        fakes.cache = cache(lastSynced: hour)
        fakes.bikeRepository = FakeBikeRepository(bikes: duplicateBikes(), failures: [:])
        let model = fakes.model()

        await model.syncNow()

        #expect(fakes.bikeRepository.storedBikes.count == 1)
        #expect(model.lastCompletedSync == now)
    }
}
