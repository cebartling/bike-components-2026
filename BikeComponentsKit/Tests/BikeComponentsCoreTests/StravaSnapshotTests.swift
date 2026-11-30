import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)
private let day: TimeInterval = 24 * 3600

private func ago(_ seconds: TimeInterval) -> Date {
    now.addingTimeInterval(-seconds)
}

struct `Strava cache rules` {
    @Test func `saving bikes keeps them seen by the sync and starts it with no resume point`() {
        var snapshot = StravaSnapshot.empty

        snapshot.saveBikes([.fixture(gearID: "b1"), .fixture(gearID: "b2")], seenBy: now)

        #expect(snapshot.bikes["b1"] == .init(value: .fixture(gearID: "b1"), seenBy: now))
        #expect(snapshot.bikes.keys.sorted() == ["b1", "b2"])
        #expect(snapshot.state.inProgress == .init(startedAt: now, resumeBefore: nil))
    }

    @Test func `saving a bike again replaces it`() {
        var snapshot = StravaSnapshot.empty
        snapshot.saveBikes([.fixture(gearID: "b1", name: "Old name")], seenBy: ago(day))

        snapshot.saveBikes([.fixture(gearID: "b1", name: "New name")], seenBy: now)

        #expect(snapshot.bikes == ["b1": .init(value: .fixture(gearID: "b1", name: "New name"), seenBy: now)])
    }

    @Test func `saving rides keeps them seen by the sync, with its resume point`() {
        var snapshot = StravaSnapshot.empty

        snapshot.saveRides([.fixture(id: "1")], seenBy: now, resumeBefore: ago(60))

        #expect(snapshot.rides == ["1": .init(value: .fixture(id: "1"), seenBy: now)])
        #expect(snapshot.state.inProgress == .init(startedAt: now, resumeBefore: ago(60)))
    }

    @Test func `a ride saved again is replaced, not duplicated`() {
        var snapshot = StravaSnapshot.empty
        snapshot.saveRides([.fixture(id: "1", name: "Old name")], seenBy: now, resumeBefore: ago(60))

        snapshot.saveRides([.fixture(id: "1", name: "New name")], seenBy: now, resumeBefore: ago(120))

        #expect(snapshot.rides == ["1": .init(value: .fixture(id: "1", name: "New name"), seenBy: now)])
    }

    @Test func `completing a sync removes what it didn't see and records it`() {
        var snapshot = StravaSnapshot.empty
        snapshot.saveBikes([.fixture(gearID: "old")], seenBy: ago(day))
        snapshot.saveRides([.fixture(id: "old")], seenBy: ago(day), resumeBefore: ago(day))
        snapshot.saveBikes([.fixture(gearID: "new")], seenBy: now)
        snapshot.saveRides([.fixture(id: "new")], seenBy: now, resumeBefore: ago(60))

        snapshot.completeSync(startedAt: now)

        #expect(snapshot.bikes.keys.sorted() == ["new"])
        #expect(snapshot.rides.keys.sorted() == ["new"])
        #expect(snapshot.state == SyncState(lastCompletedSync: now, inProgress: nil))
    }

    @Test func `purging removes what no sync has seen since the cutoff and keeps the sync state`() {
        var snapshot = StravaSnapshot.empty
        snapshot.saveBikes([.fixture(gearID: "stale")], seenBy: ago(8 * day))
        snapshot.saveRides([.fixture(id: "stale")], seenBy: ago(8 * day), resumeBefore: ago(8 * day))
        snapshot.saveBikes([.fixture(gearID: "edge")], seenBy: ago(7 * day))
        snapshot.saveRides([.fixture(id: "fresh")], seenBy: ago(day), resumeBefore: ago(day))
        let state = snapshot.state

        snapshot.purge(olderThan: ago(7 * day))

        #expect(snapshot.bikes.keys.sorted() == ["edge"])
        #expect(snapshot.rides.keys.sorted() == ["fresh"])
        #expect(snapshot.state == state)
    }

    @Test func `data is purged after 7 days`() {
        #expect(SyncPolicy.purgeCutoff(now: now) == ago(7 * day))
    }
}
