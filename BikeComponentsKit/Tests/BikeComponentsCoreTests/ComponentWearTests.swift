import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

/// What screens show of `history` at `historyNow`, with an hour-old sync caching `rides`, and
/// bike A linked to `b1` and bike B to `b2` unless a test says otherwise.
private func shown(
    _ history: ComponentHistory,
    bikes: [Bike] = [.linkedA, .linkedB],
    _ rides: [StravaActivity],
) -> ComponentWear {
    ComponentWear(
        history,
        bikes: bikes,
        snapshot: .synced(hoursAgo: 1, rides),
        calendar: .gregorianUTC,
        now: .historyNow,
    )
}

/// Every 50 km.
private let interval = ServiceInterval(distance: Measurement(value: 50, unit: .kilometers), rideTime: nil, months: nil)

/// ADR-0034: a component's wear and status, as screens show them.
struct `A component's wear and status` {
    @Test func `the wear since the interval's start counts from the latest service`() {
        let history = ComponentHistory.chain(
            [.chain(1, from: .daysAgo(30), to: nil)],
            records: [.chain(2, on: .daysAgo(10))],
        )

        let wear = shown(history, [.ride(1, at: .daysAgo(20)), .ride(2, at: .daysAgo(5))])

        #expect(wear.lifetime == .rides(2))
        #expect(wear.sinceIntervalStart == .rides(1))
    }

    /// 60 km in all is past the interval, but 20 km since the service is 40% of it.
    @Test func `the status counts the wear since the interval's start`() {
        let history = ComponentHistory.chain(
            interval: interval,
            [.chain(1, from: .daysAgo(30), to: nil)],
            records: [.chain(2, on: .daysAgo(10))],
        )
        let rides: [StravaActivity] = [
            .ride(1, at: .daysAgo(25)),
            .ride(2, at: .daysAgo(20)),
            .ride(3, at: .daysAgo(5)),
        ]

        #expect(shown(history, rides).status == .fine)
    }

    /// 20 km since the service is 40% of the 50 km interval.
    @Test func `the measures count the wear since the interval's start`() {
        let history = ComponentHistory.chain(
            interval: interval,
            [.chain(1, from: .daysAgo(30), to: nil)],
            records: [.chain(2, on: .daysAgo(10))],
        )

        let wear = shown(history, [.ride(1, at: .daysAgo(20)), .ride(2, at: .daysAgo(5))])

        #expect(wear.measures == [
            MeasureProgress(
                measure: .distance(Measurement(value: 50, unit: .kilometers), ridden: Measurement(
                    value: 20,
                    unit: .kilometers,
                )),
                share: 0.4,
                status: .fine,
            ),
        ])
    }

    @Test func `an unlinked bike before the interval's start leaves the status known`() {
        let history = ComponentHistory.chain(
            interval: interval,
            [
                .chain(1, on: .bikeB, from: .daysAgo(30), to: .daysAgo(10)),
                .chain(2, from: .daysAgo(10), to: nil),
            ],
            records: [.chain(3, on: .daysAgo(10))],
        )

        let wear = shown(history, bikes: [.linkedA, .unlinkedB], [.ride(1, at: .daysAgo(5))])

        #expect(wear.lifetime == .unknown(.unlinked))
        #expect(wear.sinceIntervalStart == .rides(1))
        #expect(wear.status == .fine)
    }

    @Test func `a retired component keeps its wear and has no status`() {
        let history = ComponentHistory.chain(
            retired: .daysAgo(10),
            interval: interval,
            [.chain(1, from: .daysAgo(30), to: nil)],
        )

        let wear = shown(history, [.ride(1, at: .daysAgo(20)), .ride(2, at: .daysAgo(5))])

        #expect(wear.lifetime == .rides(1))
        #expect(wear.sinceIntervalStart == .rides(1))
        #expect(wear.status == nil)
    }
}
