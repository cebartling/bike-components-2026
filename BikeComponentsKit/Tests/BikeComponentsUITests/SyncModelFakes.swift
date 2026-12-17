import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Synchronization
import Testing

// Fakes and helpers for the sync model's and the connect sheet model's tests.

/// The fixed date the sync model's tests run at.
let now = Date(timeIntervalSince1970: 1_700_000_000)
let hour: TimeInterval = 3600

/// The Gregorian calendar in UTC, so a component's months don't depend on the machine.
let utcCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// A sign-in's callback. The fake connection connects whatever it holds.
let callback = URL(string: "https://broker.invalid/v1/bike-components/callback?state=invented-state&code=invented")!

func ago(_ seconds: TimeInterval) -> Date {
    now.addingTimeInterval(-seconds)
}

/// `count` rides numbered from 1, a minute apart, newest first.
func someRides(_ count: Int) -> [StravaActivity] {
    (1 ... count).map { .fixture(id: "\($0)", start: ago(60 * Double($0))) }
}

/// A cache whose last sync completed `age` ago.
func cache(lastSynced age: TimeInterval) -> FakeStravaCache {
    var snapshot = StravaSnapshot.empty
    snapshot.completeSync(startedAt: ago(age))
    return FakeStravaCache(snapshot: snapshot, failures: [:])
}

/// Two bikes sharing gear ID `b1`, the first the smaller `UUID`, so it wins a merge.
func duplicateBikes() -> [Bike] {
    [
        Bike(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, gearID: "b1", name: nil),
        Bike(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, gearID: "b1", name: "Named"),
    ]
}

/// The model's current date, which a test moves.
final class Clock {
    var date = now
}

/// Records each wait and returns at once (ADR-0012).
final class RecordingSleep: Sendable {
    private let recorded = Mutex<[Duration]>([])

    var durations: [Duration] {
        recorded.withLock { $0 }
    }

    func sleep(_ duration: Duration) async throws {
        recorded.withLock { $0.append(duration) }
    }
}

/// Holds the model for a sleep that has to reach it, built before the model is.
final class ModelBox {
    var model: SyncModel?
}

/// What a fake saw the model showing.
final class ActivityLog {
    private(set) var activities: [SyncModel.Activity] = []

    func note(_ activity: SyncModel.Activity?) {
        activities.append(contentsOf: activity.map { [$0] } ?? [])
    }
}

/// Counts the waits a test's sleep is asked for.
final class WaitCounter {
    private(set) var count = 0

    /// Counts this wait and returns its number, from 1.
    func next() -> Int {
        count += 1
        return count
    }
}

/// Requests a test makes while the model is busy, and waits for later.
final class LaterRequests {
    enum Request {
        case becomeActive, syncNow, disconnect, connect
        case link(StravaBike, target: LinkTarget)
    }

    /// What each `.disconnect` request returned, in the order they returned.
    private(set) var disconnects: [Result<DisconnectOutcome, DisconnectError>] = []
    /// What each `.connect` request returned, in the order they returned.
    private(set) var connects: [ConnectOutcome] = []
    /// What each `.link` request returned, in the order they returned.
    private(set) var links: [LinkRequestOutcome] = []
    private var tasks: [Task<Void, Never>] = []
    private var arrived = 0
    private var allArrived: CheckedContinuation<Void, Never>?

    /// Makes `requests`, each in its own task, and returns once all are in the model. Each task
    /// notes its arrival just before its request, which reaches the model's queue before the
    /// task first suspends; the main actor runs nothing in between, so the last arrival means
    /// every request is in. No yield, sleep or poll (ADR-0012).
    func make(_ requests: [Request], on model: SyncModel) async {
        for request in requests {
            tasks.append(Task {
                arrive()
                switch request {
                case .becomeActive:
                    await model.appBecameActive()
                case .syncNow:
                    await model.syncNow()
                case .disconnect:
                    await disconnects.append(model.disconnect())
                case .connect:
                    await connects.append(model.connect(callback: callback, request: FakeSourceConnection.request))
                case let .link(stravaBike, target):
                    await links.append(model.link(stravaBike, as: target))
                }
            })
        }
        // The tasks can't start before this suspends, so the continuation is in place first.
        await withCheckedContinuation { allArrived = $0 }
    }

    func finished() async {
        for task in tasks {
            await task.value
        }
    }

    private func arrive() {
        arrived += 1
        if arrived == tasks.count {
            allArrived?.resume()
            allArrived = nil
        }
    }
}

/// The fakes behind one model, new for each test (ADR-0012).
struct Fakes {
    var connection = FakeSourceConnection(status: .connected, failures: [:])
    var bikes = FakeBikeSource(bikes: [.fixture(gearID: "b1")])
    var rides = FakeRideSource(activities: someRides(3), pageSizeCap: nil, interruptions: [:])
    var cache = FakeStravaCache(snapshot: .empty, failures: [:])
    var bikeRepository = FakeBikeRepository(bikes: [], failures: [:])
    /// Over its own app data: a test that needs components builds both repositories over one.
    var componentRepository = FakeComponentRepository(
        data: FakeAppData(bikes: [], components: [], installations: [], serviceRecords: []),
        failures: [:],
    )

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
            bikeRepository: bikeRepository,
            now: { clock.date },
            sleep: sleep,
        )
    }

    /// The root screen's model over these fakes, with `syncModel` behind it and its Spares & retired
    /// and Strava screens.
    func rootModel(syncModel: SyncModel) -> RootModel {
        RootModel(
            bikeRepository: bikeRepository,
            cache: cache,
            syncModel: syncModel,
            now: { now },
            makeBikeModel: { bikeModel(id: $0, syncModel: syncModel) },
            makeSparesModel: { sparesModel(syncModel: syncModel) },
            makeStravaModel: {
                StravaModel(
                    connection: connection,
                    cache: cache,
                    syncModel: syncModel,
                    now: { now },
                    makeConnectModel: { ConnectStravaModel(connection: connection, syncModel: syncModel) },
                )
            },
            makeLinkBikeModel: { linkBikeModel($0, syncModel: syncModel) },
            makeComponentModel: { componentModel(id: $0, syncModel: syncModel) },
        )
    }

    /// The component screen's model for component `id` over these fakes, with `syncModel` behind it.
    func componentModel(id: UUID, syncModel: SyncModel) -> ComponentModel {
        ComponentModel(
            id: id,
            bikeRepository: bikeRepository,
            componentRepository: componentRepository,
            cache: cache,
            syncModel: syncModel,
            now: { now },
            calendar: utcCalendar,
        )
    }

    /// The bike screen's model for bike `id` over these fakes, with `syncModel` behind it.
    func bikeModel(id: UUID, syncModel: SyncModel) -> BikeModel {
        BikeModel(
            id: id,
            bikeRepository: bikeRepository,
            componentRepository: componentRepository,
            cache: cache,
            syncModel: syncModel,
            now: { now },
            calendar: utcCalendar,
            makeLinkBikeModel: { linkBikeModel($0, syncModel: syncModel) },
            makeAddComponentModel: addComponentModel,
        )
    }

    /// The Spares & retired screen's model over these fakes, with `syncModel` behind it.
    func sparesModel(syncModel: SyncModel) -> SparesModel {
        SparesModel(
            bikeRepository: bikeRepository,
            componentRepository: componentRepository,
            cache: cache,
            syncModel: syncModel,
            now: { now },
            calendar: utcCalendar,
            makeAddComponentModel: addComponentModel,
        )
    }

    /// The add-component sheet's model for `target` over these fakes.
    func addComponentModel(_ target: AddComponentModel.Target) -> AddComponentModel {
        AddComponentModel(target: target, componentRepository: componentRepository, now: { now })
    }

    /// The link sheet's model for `target` over these fakes, with `syncModel` behind it.
    func linkBikeModel(_ target: LinkBikeModel.Target, syncModel: SyncModel) -> LinkBikeModel {
        LinkBikeModel(target: target, bikeRepository: bikeRepository, cache: cache, syncModel: syncModel, now: { now })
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
