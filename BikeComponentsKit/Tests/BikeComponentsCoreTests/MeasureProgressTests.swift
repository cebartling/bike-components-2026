import BikeComponentsCore
import Foundation
import Testing

/// Midnight UTC on the day given.
private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar.gregorianUTC.date(from: DateComponents(year: year, month: month, day: day))!
}

private func kilometers(_ value: Double) -> Measurement<UnitLength> {
    Measurement(value: value, unit: .kilometers)
}

/// The chain serviced on April 1 2026, whose month runs 30 days, tracked by `interval`.
private func serviced(_ interval: ServiceInterval?, retired: Date? = nil) -> ComponentHistory {
    .chain(retired: retired, interval: interval, records: [.chain(1, on: day(2026, 4, 1))])
}

/// The measures of `history` with `wear` since its interval's start, at `now`.
private func measures(
    _ history: ComponentHistory,
    _ wear: WearTotal,
    at now: Date = day(2026, 4, 16),
) -> [MeasureProgress] {
    MeasureProgress.measures(of: history, sinceIntervalStart: wear, calendar: .gregorianUTC, now: now)
}

/// ADR-0034: how far each measure of a component's interval has run, for the component's screen.
struct `Measure progress` {
    @Test func `a distance shows the distance ridden since the interval's start and its share`() {
        let history = serviced(ServiceInterval(distance: kilometers(1000), rideTime: nil, months: nil))
        let wear = WearTotal.known(Wear(distance: kilometers(500), movingTime: .zero))

        #expect(measures(history, wear) == [
            MeasureProgress(measure: .distance(kilometers(1000), ridden: kilometers(500)), share: 0.5, status: .fine),
        ])
    }

    @Test func `a ride time shows the moving time since the interval's start and its share`() {
        let history = serviced(ServiceInterval(distance: nil, rideTime: .seconds(10 * 3600), months: nil))
        let wear = WearTotal.known(Wear(distance: kilometers(0), movingTime: .seconds(9 * 3600)))

        #expect(measures(history, wear) == [
            MeasureProgress(
                measure: .rideTime(.seconds(10 * 3600), ridden: .seconds(9 * 3600)),
                share: 0.9,
                status: .due,
            ),
        ])
    }

    /// Serviced on April 1, so the month ends on May 1, and April 16 is half of it.
    @Test func `months end that many months after the interval's start`() {
        let history = serviced(ServiceInterval(distance: nil, rideTime: nil, months: 1))

        #expect(measures(history, .known(.zero)) == [
            MeasureProgress(measure: .months(1, ends: day(2026, 5, 1)), share: 0.5, status: .fine),
        ])
    }

    @Test func `months before the interval starts have no end and nothing used`() {
        let history = ComponentHistory.chain(interval: ServiceInterval(distance: nil, rideTime: nil, months: 1))

        #expect(measures(history, .known(.zero)) == [
            MeasureProgress(measure: .months(1, ends: nil), share: 0, status: .fine),
        ])
    }

    @Test(arguments: [MissingWear.unlinked, .notSynced])
    func `a distance or ride time has no share while the wear is unknown`(why: MissingWear) {
        let history = serviced(ServiceInterval(distance: kilometers(1000), rideTime: .seconds(3600), months: nil))

        #expect(measures(history, .unknown(why)) == [
            MeasureProgress(measure: .distance(kilometers(1000), ridden: nil), share: nil, status: .unknown(why)),
            MeasureProgress(measure: .rideTime(.seconds(3600), ridden: nil), share: nil, status: .unknown(why)),
        ])
    }

    @Test func `the measures come in the order distance, ride time, months`() {
        let history = serviced(ServiceInterval(distance: kilometers(1000), rideTime: .seconds(3600), months: 1))

        let measured = measures(history, .known(.zero)).map(\.measure)

        #expect(measured == [
            .distance(kilometers(1000), ridden: kilometers(0)),
            .rideTime(.seconds(3600), ridden: .zero),
            .months(1, ends: day(2026, 5, 1)),
        ])
    }

    @Test func `a retired component or one without an interval has no measures`() {
        let tracked = ServiceInterval(distance: kilometers(1000), rideTime: nil, months: 1)

        #expect(measures(serviced(tracked, retired: day(2026, 4, 2)), .known(.zero)).isEmpty)
        #expect(measures(serviced(nil), .known(.zero)).isEmpty)
    }
}
