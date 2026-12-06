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

/// What each `link()` asked for during a disconnect answered.
private final class LinkResults {
    private(set) var results: [Bool] = []

    func note(_ result: Bool) {
        results.append(result)
    }
}

/// Taps Link twice from inside a sync, and notes what the sheet showed while the first link
/// waited behind it.
private final class LinkDuringSync {
    struct Seen: Equatable {
        let isLinking: Bool
        let canLink: Bool
    }

    var model: LinkBikeModel?
    private(set) var seen: Seen?
    private(set) var first: Task<Bool, Never>?
    private(set) var second: Task<Bool, Never>?
    private var arrived: CheckedContinuation<Void, Never>?

    func start() async {
        guard let model else { return }
        first = await tap(model)
        seen = Seen(isLinking: model.isLinking, canLink: model.canLink)
        // Not awaited here: a second link that queued would wait for this sync, which waits for us.
        second = await tap(model)
    }

    /// Starts `link()` in its own task and returns once that task has queued its link or
    /// returned: it can't start before this suspends, and runs from its arrival to there without
    /// suspending, as `LaterRequests` does (ADR-0012: no yield, sleep or poll).
    private func tap(_ model: LinkBikeModel) async -> Task<Bool, Never> {
        let task = Task {
            arrived?.resume()
            arrived = nil
            return await model.link()
        }
        await withCheckedContinuation { arrived = $0 }
        return task
    }
}

private func fakes(
    stravaBikes: [StravaBike] = [.fixture(gearID: "b1", name: "Road")],
    bikes: [Bike] = [],
    failures: [FakeBikeRepository.Method: RepositoryError] = [:],
) -> Fakes {
    var fakes = Fakes()
    fakes.cache = syncedCache(stravaBikes)
    fakes.bikeRepository = FakeBikeRepository(bikes: bikes, failures: failures)
    return fakes
}

struct `Link sheet` {
    @Test func `it offers the cached Strava bikes no bike is linked to, primary first then by name`() async {
        let fakes = fakes(
            stravaBikes: [
                .fixture(gearID: "b1", name: "bike 10", isPrimary: false),
                .fixture(gearID: "b2", name: "Bike 9", isPrimary: false),
                .fixture(gearID: "b3", name: "Linked", isPrimary: false),
                .fixture(gearID: "b4", name: "Zed", isPrimary: true),
            ],
            bikes: [Bike(id: bikeID, gearID: "b3", name: nil)],
        )
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())

        await model.load()

        #expect(model.offer == .shown(["b4", "b2", "b1"].map { gearID in
            fakes.cache.snapshot.bikes[gearID]!.value
        }))
    }

    @Test func `nothing is offered before a sync`() async {
        let fakes = Fakes()
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())

        await model.load()

        #expect(model.offer == .notSynced)
    }

    @Test func `nothing is offered once every Strava bike is linked`() async {
        let fakes = fakes(bikes: [Bike(id: bikeID, gearID: "b1", name: nil)])
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())

        await model.load()

        #expect(model.offer == .allLinked)
    }

    @Test func `a store that can't be read fails the load`() async {
        let failed = RepositoryError.unreadableRecord(detail: "BikeRecord: invented")
        let fakes = fakes(failures: [.bikes: failed])
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())

        await model.load()

        #expect(model.offer == .failed(failed))
    }

    @Test func `linking needs a Strava bike chosen from the list`() async {
        let fakes = fakes()
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())
        await model.load()
        #expect(!model.canLink)

        model.selectedGearID = "b9"
        #expect(!model.canLink)
        #expect(await !model.link())
        #expect(fakes.bikeRepository.storedBikes.isEmpty)

        model.selectedGearID = "b1"
        #expect(model.canLink)
    }

    @Test func `a reload drops a choice the list no longer offers`() async {
        let fakes = fakes()
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"

        try? await fakes.bikeRepository.insert(Bike(id: bikeID, gearID: "b1", name: nil))
        await model.load()

        #expect(model.selectedGearID == nil)
    }

    /// The sheet reloads on every saved sync page, so a reload mustn't clear the choice.
    @Test func `a reload keeps a choice the list still offers`() async {
        let fakes = fakes(stravaBikes: [.fixture(gearID: "b1"), .fixture(gearID: "b2")])
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"

        try? await fakes.bikeRepository.insert(Bike(id: bikeID, gearID: "b2", name: nil))
        await model.load()

        #expect(model.selectedGearID == "b1")
        #expect(model.canLink)
    }

    /// The sheet waits for a link queued behind a sync (ADR-0025): it shows the link running and
    /// takes no second one meanwhile.
    @Test func `while a link waits behind a sync, the sheet shows it and takes no second link`() async {
        var fakes = fakes()
        let probe = LinkDuringSync()
        fakes.rides = FakeRideSource(activities: someRides(3), pageSizeCap: 2, interruptions: [2: .run {
            await probe.start()
        }])
        let syncModel = fakes.model()
        let model = fakes.linkBikeModel(.newBike, syncModel: syncModel)
        probe.model = model
        await model.load()
        model.selectedGearID = "b1"

        await syncModel.syncNow()

        #expect(probe.seen == LinkDuringSync.Seen(isLinking: true, canLink: false))
        #expect(await probe.first?.value == true)
        // A second link that ran would find Strava's bike taken and set `notOffered`.
        #expect(await probe.second?.value == false)
        #expect(model.failure == nil)
        #expect(!model.isLinking)
        #expect(fakes.bikeRepository.storedBikes.map(\.gearID) == ["b1"])
    }

    @Test func `a link as a new bike saves the typed name, never Strava's, and closes the sheet`() async {
        let fakes = fakes()
        let syncModel = fakes.model()
        let model = fakes.linkBikeModel(.newBike, syncModel: syncModel)
        await model.load()
        model.selectedGearID = "b1"
        model.name = "  Commuter "

        let closes = await model.link()

        #expect(closes)
        #expect(fakes.bikeRepository.storedBikes.map(\.gearID) == ["b1"])
        #expect(fakes.bikeRepository.storedBikes.map(\.name) == ["Commuter"])
        #expect(model.failure == nil)
        #expect(!model.isLinking)
        #expect(syncModel.savedChanges == 1)
    }

    @Test func `a new bike without a typed name has none`() async {
        let fakes = fakes()
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"

        #expect(await model.link())
        #expect(fakes.bikeRepository.storedBikes.map(\.name) == [nil])
    }

    @Test func `a link to an existing bike keeps its name`() async {
        let fakes = fakes(bikes: [Bike(id: bikeID, gearID: nil, name: "Old")])
        let model = fakes.linkBikeModel(.existingBike(bikeID), syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"
        // The sheet shows no name field for an existing bike; a stray value is ignored.
        model.name = "Ignored"

        #expect(await model.link())
        #expect(fakes.bikeRepository.storedBikes == [Bike(id: bikeID, gearID: "b1", name: "Old")])
    }

    /// The bike screen behind the sheet reloads and shows the bike gone (ADR-0031).
    @Test func `a link to a bike that is gone closes the sheet`() async {
        let fakes = fakes()
        let model = fakes.linkBikeModel(.existingBike(bikeID), syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"

        #expect(await model.link())
        #expect(model.failure == nil)
        #expect(fakes.bikeRepository.storedBikes.isEmpty)
    }

    @Test func `a Strava bike the list no longer offers is an alert, and the list reloads`() async {
        let fakes = fakes()
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"
        try? await fakes.bikeRepository.insert(Bike(id: bikeID, gearID: "b1", name: nil))

        #expect(await !model.link())
        #expect(model.failure == .notOffered)
        #expect(model.offer == .allLinked)
        #expect(!model.isLinking)
    }

    /// A link queued behind a sync, left by closing the sheet, can link the bike before a second
    /// one runs: the second never replaces it.
    @Test func `a link to a bike linked since is an alert`() async {
        let fakes = fakes(
            stravaBikes: [.fixture(gearID: "b1"), .fixture(gearID: "b2")],
            bikes: [Bike(id: bikeID, gearID: nil, name: nil)],
        )
        let model = fakes.linkBikeModel(.existingBike(bikeID), syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"
        _ = try? await fakes.bikeRepository.save(Bike(id: bikeID, gearID: "b2", name: nil))

        #expect(await !model.link())
        #expect(model.failure == .alreadyLinked)
        #expect(fakes.bikeRepository.storedBikes == [Bike(id: bikeID, gearID: "b2", name: nil)])
    }

    @Test func `a link dropped by a disconnect is an alert`() async {
        let fakes = fakes()
        let syncModel = fakes.model()
        let model = fakes.linkBikeModel(.newBike, syncModel: syncModel)
        await model.load()
        model.selectedGearID = "b1"
        let closed = LinkResults()
        // The link is asked for while the disconnect revokes, so the disconnect drops it.
        fakes.connection.whileRevoking {
            await closed.note(model.link())
        }

        _ = await syncModel.disconnect()

        #expect(closed.results == [false])
        #expect(model.failure == .disconnecting)
        #expect(fakes.bikeRepository.storedBikes.isEmpty)
    }

    @Test func `a failed link is an alert, which closing clears`() async {
        let failed = RepositoryError.storeFailed(detail: "Bike insert: invented")
        let fakes = fakes(failures: [.insert: failed])
        let model = fakes.linkBikeModel(.newBike, syncModel: fakes.model())
        await model.load()
        model.selectedGearID = "b1"

        #expect(await !model.link())
        #expect(model.failure == .repository(failed))

        model.dismissFailure()
        #expect(model.failure == nil)
    }
}
