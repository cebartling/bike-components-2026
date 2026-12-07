import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

private let bikeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

/// A cache holding `stravaBikes`, from a sync that completed an hour ago.
private func syncedCache(_ stravaBikes: [StravaBike]) -> FakeStravaCache {
    var snapshot = StravaSnapshot.empty
    snapshot.saveBikes(stravaBikes, seenBy: ago(hour))
    snapshot.completeSync(startedAt: ago(hour))
    return FakeStravaCache(snapshot: snapshot, failures: [:])
}

private func fakes(bikes: [Bike], failures: [FakeBikeRepository.Method: RepositoryError] = [:]) -> Fakes {
    var fakes = Fakes()
    fakes.bikeRepository = FakeBikeRepository(bikes: bikes, failures: failures)
    return fakes
}

private func model(_ fakes: Fakes) -> BikeModel {
    fakes.bikeModel(id: bikeID, syncModel: fakes.model())
}

struct `Bike screen` {
    @Test func `a linked bike shows its own name and Strava's details`() async {
        var fakes = fakes(bikes: [Bike(id: bikeID, gearID: "b1", name: "Commuter")])
        let stravaBike = StravaBike.fixture(gearID: "b1", name: "Road")
        fakes.cache = syncedCache([stravaBike])
        let model = model(fakes)

        await model.load()

        guard case let .shown(shown) = model.content else {
            Issue.record("Expected the bike, got \(model.content)")
            return
        }
        #expect(shown.ownName == "Commuter")
        #expect(shown.details.name == .named("Commuter"))
        #expect(shown.details.strava == .cached(stravaBike))
    }

    @Test(arguments: [
        (nil, MissingStravaDetails.unlinked),
        ("b1", .notSynced),
        ("b9", .notInBikeList),
    ] as [(String?, MissingStravaDetails)])
    func `an unnamed bike without Strava's details shows why`(gearID: String?, why: MissingStravaDetails) async {
        var fakes = fakes(bikes: [Bike(id: bikeID, gearID: gearID, name: nil)])
        // Only `notSynced` has no completed sync: the others hold Strava bike `b1`.
        if why != .notSynced {
            fakes.cache = syncedCache([.fixture(gearID: "b1", name: "Road")])
        }
        let model = model(fakes)

        await model.load()

        guard case let .shown(shown) = model.content else {
            Issue.record("Expected the bike, got \(model.content)")
            return
        }
        #expect(shown.ownName == nil)
        #expect(shown.details.name == .unnamed(why))
        #expect(shown.details.strava == .missing(why))
    }

    /// Counted once, so the sidebar reloads and clears the selection (ADR-0014).
    @Test func `a bike that is gone shows that it no longer exists and is counted once`() async {
        let model = model(fakes(bikes: []))

        await model.load()
        await model.load()

        #expect(model.content == .gone)
        #expect(model.savedChanges == 1)
    }

    @Test func `a store that can't be read fails the load`() async {
        let model = model(fakes(bikes: [], failures: [.bikes: .storeFailed(detail: "Fetch: X 1")]))

        await model.load()

        #expect(model.content == .failed(.storeFailed(detail: "Fetch: X 1")))
    }

    @Test func `a cache that can't be read fails the load`() async {
        var fakes = fakes(bikes: [Bike(id: bikeID, gearID: nil, name: "Road")])
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.load: .storeFailed(detail: "Cache read: X 1")])
        let model = model(fakes)

        await model.load()

        #expect(model.content == .failed(.storeFailed(detail: "Cache read: X 1")))
    }

    @Test func `a rename saves the name, reloads and counts the write`() async {
        let fakes = fakes(bikes: [Bike(id: bikeID, gearID: "b1", name: "Old")])
        let model = model(fakes)
        await model.load()

        await model.rename(to: "  New  ")

        #expect(fakes.bikeRepository.storedBikes == [Bike(id: bikeID, gearID: "b1", name: "New")])
        guard case let .shown(shown) = model.content else {
            Issue.record("Expected the bike, got \(model.content)")
            return
        }
        #expect(shown.ownName == "New")
        #expect(model.savedChanges == 1)
        #expect(model.failure == nil)
    }

    @Test func `an empty rename clears the bike's own name`() async {
        let fakes = fakes(bikes: [Bike(id: bikeID, gearID: nil, name: "Old")])
        let model = model(fakes)
        await model.load()

        await model.rename(to: " ")

        #expect(fakes.bikeRepository.storedBikes == [Bike(id: bikeID, gearID: nil, name: nil)])
        guard case let .shown(shown) = model.content else {
            Issue.record("Expected the bike, got \(model.content)")
            return
        }
        #expect(shown.details.name == .unnamed(.unlinked))
    }

    @Test func `renaming a bike that is gone shows that it no longer exists`() async throws {
        let fakes = fakes(bikes: [Bike(id: bikeID, gearID: nil, name: "Old")])
        let model = model(fakes)
        await model.load()
        try await fakes.bikeRepository.delete(bikeID)

        await model.rename(to: "New")

        #expect(model.content == .gone)
        #expect(model.savedChanges == 1)
        #expect(model.failure == nil)
    }

    @Test func `a failed rename keeps the screen and shows the failure`() async {
        let bike = Bike(id: bikeID, gearID: nil, name: "Old")
        let model = model(fakes(bikes: [bike], failures: [.rename: .storeFailed(detail: "Save: X 1")]))
        await model.load()
        let before = model.content

        await model.rename(to: "New")

        #expect(model.failure == .rename(.storeFailed(detail: "Save: X 1")))
        #expect(model.content == before)
        #expect(model.savedChanges == 0)
    }

    /// The screen shows the bike gone even if the sidebar's reload, which clears the selection,
    /// fails.
    @Test func `a delete removes the bike, shows it gone and counts the write`() async {
        let fakes = fakes(bikes: [Bike(id: bikeID, gearID: "b1", name: "Old")])
        let model = model(fakes)
        await model.load()

        await model.delete()

        #expect(fakes.bikeRepository.storedBikes.isEmpty)
        #expect(model.content == .gone)
        #expect(model.savedChanges == 1)
        #expect(model.failure == nil)
    }

    @Test func `a failed delete keeps the bike and shows the failure`() async {
        let bike = Bike(id: bikeID, gearID: nil, name: "Old")
        let fakes = fakes(bikes: [bike], failures: [.delete: .storeFailed(detail: "Save: X 1")])
        let model = model(fakes)
        await model.load()

        await model.delete()

        #expect(fakes.bikeRepository.storedBikes == [bike])
        #expect(model.failure == .delete(.storeFailed(detail: "Save: X 1")))
        #expect(model.savedChanges == 0)
    }

    @Test func `dismissing the failure clears it`() async {
        let model = model(fakes(bikes: [], failures: [.delete: .storeFailed(detail: "Save: X 1")]))
        await model.delete()

        model.dismissFailure()

        #expect(model.failure == nil)
    }

    @Test func `an unlinked bike offers the link sheet, which links this bike`() async {
        let model = model(fakes(bikes: [Bike(id: bikeID, gearID: nil, name: nil)]))
        await model.load()
        #expect(model.canLink)

        model.showLink()

        #expect(model.sheet == .link)
        #expect(model.makeLinkModel().target == .existingBike(bikeID))
    }

    @Test(arguments: ["b1", "b9"])
    func `a linked bike offers no link`(gearID: String) async {
        var fakes = fakes(bikes: [Bike(id: bikeID, gearID: gearID, name: nil)])
        fakes.cache = syncedCache([.fixture(gearID: "b1")])
        let model = model(fakes)

        await model.load()

        #expect(!model.canLink)
    }

    @Test func `a bike not loaded yet offers no link`() {
        #expect(!model(fakes(bikes: [Bike(id: bikeID, gearID: nil, name: nil)])).canLink)
    }
}
