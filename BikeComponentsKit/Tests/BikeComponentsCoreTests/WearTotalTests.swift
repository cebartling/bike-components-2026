import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

/// The wear of `history` from `since` (`nil`: over every installation) at `historyNow`, with
/// bike A linked to `b1` and bike B to `b2` unless a test says otherwise.
private func wear(
    _ history: ComponentHistory,
    since: Date? = nil,
    bikes: [Bike] = [.linkedA, .linkedB],
    in snapshot: StravaSnapshot,
) -> WearTotal {
    WearTotal(history, since: since, bikes: bikes, snapshot: snapshot, now: .historyNow)
}

/// A component of `kind` on bike A for the last 30 days.
private func installed(_ kind: ComponentKind) -> ComponentHistory {
    let component = Component(
        id: .chainID,
        kind: kind,
        name: nil,
        brand: nil,
        model: nil,
        notes: nil,
        purchased: nil,
        retired: nil,
        interval: nil,
    )
    return ComponentHistory(
        component: component,
        installations: [.chain(1, from: .daysAgo(30), to: nil)],
        serviceRecords: [],
    )
}

/// ADR-0034: a component's wear is summed from the cached rides inside its installations.
struct `Wear totals` {
    @Test(arguments: [1, nil, 49] as [Double?])
    func `a component never installed has no wear, synced or not`(syncedHoursAgo: Double?) {
        let snapshot = StravaSnapshot.synced(hoursAgo: syncedHoursAgo, [.ride(1, at: .daysAgo(5))])

        #expect(wear(.chain(), in: snapshot) == .known(.zero))
    }

    @Test func `the rides on its bike inside an installation count`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(10))])
        let rides: [StravaActivity] = [
            .ride(1, at: .daysAgo(35)),
            .ride(2, at: .daysAgo(25), kilometers: 20, hours: 1),
            .ride(3, at: .daysAgo(15), kilometers: 32.5, hours: 2),
            .ride(4, at: .daysAgo(5)),
        ]

        #expect(wear(history, in: .synced(hoursAgo: 1, rides)) == .known(Wear(
            distance: Measurement(value: 52.5, unit: .kilometers),
            movingTime: .seconds(3 * 3600),
        )))
    }

    @Test func `a ride counts from an installation's start and not from its end`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(10))])
        let rides: [StravaActivity] = [.ride(1, at: .daysAgo(30)), .ride(2, at: .daysAgo(10))]

        #expect(wear(history, in: .synced(hoursAgo: 1, rides)) == .rides(1))
    }

    @Test func `an open installation counts the rides up to now`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(10), to: nil)])
        let rides: [StravaActivity] = [
            .ride(1, at: .daysAgo(5)),
            .ride(2, at: Date.historyNow.addingTimeInterval(-1)),
            .ride(3, at: .justAfterNow),
        ]

        #expect(wear(history, in: .synced(hoursAgo: 1, rides)) == .rides(2))
    }

    @Test func `rides on another gear ID or on no bike don't count`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: nil)])
        let rides: [StravaActivity] = [.ride(1, on: "b2", at: .daysAgo(20)), .ride(2, on: nil, at: .daysAgo(10))]

        #expect(wear(history, in: .synced(hoursAgo: 1, rides)) == .known(.zero))
    }

    @Test func `rides count on each bike it has been on, by that bike's gear ID`() {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(10)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])
        let rides: [StravaActivity] = [
            .ride(1, on: "b1", at: .daysAgo(20)),
            .ride(2, on: "b2", at: .daysAgo(20)),
            .ride(3, on: "b1", at: .daysAgo(5)),
            .ride(4, on: "b2", at: .daysAgo(5)),
        ]

        #expect(wear(history, in: .synced(hoursAgo: 1, rides)) == .rides(2))
    }

    @Test(arguments: ComponentKind.allCases)
    func `trainer rides count for drivetrain kinds only`(kind: ComponentKind) {
        let rides: [StravaActivity] = [
            .ride(1, at: .daysAgo(20)),
            .ride(2, at: .daysAgo(15), isTrainer: true),
            .ride(3, at: .daysAgo(10), sportType: "VirtualRide"),
        ]

        #expect(wear(installed(kind), in: .synced(hoursAgo: 1, rides)) == .rides(kind.isDrivetrain ? 3 : 1))
    }

    /// Stored from two devices (ADR-0009), on two bikes holding one gear ID until reconciliation.
    /// Core reads the first as ending when the second starts, so the ride is in the second only.
    @Test func `a ride on a duplicate bike's gear ID counts through installations stored overlapping`() {
        let duplicates = [Bike.linkedA, Bike(id: .bikeB, gearID: "b1", name: nil)]
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(5)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])

        #expect(wear(history, bikes: duplicates, in: .synced(hoursAgo: 1, [.ride(1, at: .daysAgo(7))])) == .rides(1))
    }

    @Test(arguments: [1, nil] as [Double?])
    func `an installation on an unlinked bike makes the wear unknown, synced or not`(syncedHoursAgo: Double?) {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(10)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])
        let snapshot = StravaSnapshot.synced(hoursAgo: syncedHoursAgo, [.ride(1, at: .daysAgo(20))])

        #expect(wear(history, bikes: [.linkedA, .unlinkedB], in: snapshot) == .unknown(.unlinked))
    }

    /// Deleted since the history was read, here or on another device.
    @Test func `an installation on a bike that isn't among the bikes counts as on an unlinked bike`() {
        let history = ComponentHistory.chain([.chain(1, on: .bikeB, from: .daysAgo(30), to: nil)])

        #expect(wear(history, bikes: [.linkedA], in: .synced(hoursAgo: 1)) == .unknown(.unlinked))
    }

    @Test(arguments: [nil, 48] as [Double?])
    func `without cached data shown the wear isn't known`(syncedHoursAgo: Double?) {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: nil)])
        let snapshot = StravaSnapshot.synced(hoursAgo: syncedHoursAgo, [.ride(1, at: .daysAgo(20))])

        #expect(wear(history, in: snapshot) == .unknown(.notSynced))
    }

    /// ADR-0030.
    @Test func `a bike missing from Strava's bike list still counts its rides`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: nil)])
        let snapshot = StravaSnapshot.synced(hoursAgo: 1, [.ride(1, at: .daysAgo(20))], stravaBikes: [])

        #expect(wear(history, in: snapshot) == .rides(1))
    }

    @Test func `a retired component counts no rides after its retirement`() {
        let history = ComponentHistory.chain(retired: .daysAgo(10), [.chain(1, from: .daysAgo(30), to: nil)])
        let rides: [StravaActivity] = [.ride(1, at: .daysAgo(20)), .ride(2, at: .daysAgo(5))]

        #expect(wear(history, in: .synced(hoursAgo: 1, rides)) == .rides(1))
    }

    /// Installed at the same time on two devices (ADR-0009): the first in `UUID` order is read as
    /// ending as it starts.
    @Test func `an installation read as holding no time doesn't make the wear unknown`() {
        let history = ComponentHistory.chain([
            .chain(1, on: .bikeB, from: .daysAgo(10), to: nil),
            .chain(2, from: .daysAgo(10), to: nil),
        ])
        let snapshot = StravaSnapshot.synced(hoursAgo: 1, [.ride(1, at: .daysAgo(5))])

        #expect(wear(history, bikes: [.linkedA, .unlinkedB], in: snapshot) == .rides(1))
    }

    @Test func `the wear since a time counts the rides from then`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: nil)])
        let rides: [StravaActivity] = [
            .ride(1, at: .daysAgo(20)),
            .ride(2, at: .daysAgo(10)),
            .ride(3, at: .daysAgo(5)),
        ]

        #expect(wear(history, since: .daysAgo(10), in: .synced(hoursAgo: 1, rides)) == .rides(2))
    }

    @Test func `an installation ended by the time since doesn't make that wear unknown`() {
        let history = ComponentHistory.chain([
            .chain(1, on: .bikeB, from: .daysAgo(30), to: .daysAgo(10)),
            .chain(2, from: .daysAgo(10), to: nil),
        ])
        let snapshot = StravaSnapshot.synced(hoursAgo: 1, [.ride(1, at: .daysAgo(5))])
        let bikes: [Bike] = [.linkedA, .unlinkedB]

        #expect(wear(history, since: .daysAgo(10), bikes: bikes, in: snapshot) == .rides(1))
        #expect(wear(history, bikes: bikes, in: snapshot) == .unknown(.unlinked))
    }

    @Test(arguments: [1, nil] as [Double?])
    func `with no installation since the time that wear is zero, synced or not`(syncedHoursAgo: Double?) {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(10))])
        let snapshot = StravaSnapshot.synced(hoursAgo: syncedHoursAgo, [.ride(1, at: .daysAgo(20))])

        #expect(wear(history, since: .daysAgo(5), in: snapshot) == .known(.zero))
    }
}
