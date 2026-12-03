import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)
private let hour: TimeInterval = 3600
private let bikeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

/// A snapshot whose last completed sync was `age` ago, caching `bikes`.
private func snapshot(syncedAgo age: TimeInterval?, bikes: [StravaBike]) -> StravaSnapshot {
    let synced = age.map { now.addingTimeInterval(-$0) }
    return StravaSnapshot(
        bikes: Dictionary(uniqueKeysWithValues: bikes.map { ($0.gearID, .init(value: $0, seenBy: synced ?? now)) }),
        rides: [:],
        state: SyncState(lastCompletedSync: synced, inProgress: nil),
    )
}

/// A bike's gear ID and the age of the last completed sync, and why Strava's details are missing.
struct Missing: Sendable {
    let gearID: String?
    let syncedAgo: TimeInterval?
    let why: MissingStravaDetails
}

/// ADR-0026, ADR-0029, ADR-0030: what screens show of a bike.
struct `Bike details` {
    private let stravaBike = StravaBike.fixture(gearID: "b1", name: "Strava name")

    @Test func `a linked bike with cached data shows Strava's details`() {
        let bike = Bike(id: bikeID, gearID: "b1", name: nil)

        let details = BikeDetails(bike, snapshot: snapshot(syncedAgo: hour, bikes: [stravaBike]), now: now)

        #expect(details.strava == .cached(stravaBike))
        #expect(details.name == .named("Strava name"))
    }

    @Test func `the bike's own name comes before Strava's`() {
        let bike = Bike(id: bikeID, gearID: "b1", name: "My name")

        let details = BikeDetails(bike, snapshot: snapshot(syncedAgo: hour, bikes: [stravaBike]), now: now)

        #expect(details.name == .named("My name"))
        #expect(details.strava == .cached(stravaBike))
    }

    @Test(arguments: [
        Missing(gearID: nil, syncedAgo: nil, why: .unlinked),
        Missing(gearID: nil, syncedAgo: 49 * hour, why: .unlinked),
        Missing(gearID: "b1", syncedAgo: nil, why: .notSynced),
        Missing(gearID: "b1", syncedAgo: 48 * hour, why: .notSynced),
        Missing(gearID: "b2", syncedAgo: nil, why: .notSynced),
        Missing(gearID: "b2", syncedAgo: hour, why: .notInBikeList),
    ])
    func `a bike without Strava's details says why`(row: Missing) {
        let bike = Bike(id: bikeID, gearID: row.gearID, name: nil)

        let details = BikeDetails(bike, snapshot: snapshot(syncedAgo: row.syncedAgo, bikes: [stravaBike]), now: now)

        #expect(details.strava == .missing(row.why))
        #expect(details.name == .unnamed(row.why))
    }

    @Test func `a bike's own name is shown without Strava's details`() {
        let bike = Bike(id: bikeID, gearID: nil, name: "My name")

        let details = BikeDetails(bike, snapshot: .empty, now: now)

        #expect(details.name == .named("My name"))
        #expect(details.strava == .missing(.unlinked))
    }
}

/// ADR-0030: the Strava bikes a link offers.
struct `Bikes to link` {
    private let cached: [StravaBike] = [.fixture(gearID: "b1"), .fixture(gearID: "b2"), .fixture(gearID: "b3")]

    @Test func `cached bikes no bike holds are offered`() {
        let bikes = [
            Bike(id: bikeID, gearID: "b2", name: nil),
            Bike(id: UUID(), gearID: nil, name: "Unlinked"),
        ]

        let offered = snapshot(syncedAgo: hour, bikes: cached).bikesToLink(besides: bikes, now: now)

        #expect(offered.map(\.gearID).sorted() == ["b1", "b3"])
    }

    @Test func `every cached bike is offered when no bike is linked`() {
        let offered = snapshot(syncedAgo: hour, bikes: cached).bikesToLink(besides: [], now: now)

        #expect(offered.map(\.gearID).sorted() == ["b1", "b2", "b3"])
    }

    @Test(arguments: [nil, 48 * hour] as [TimeInterval?])
    func `nothing is offered while cached data isn't shown`(syncedAgo: TimeInterval?) {
        let offered = snapshot(syncedAgo: syncedAgo, bikes: cached).bikesToLink(besides: [], now: now)

        #expect(offered.isEmpty)
    }
}
