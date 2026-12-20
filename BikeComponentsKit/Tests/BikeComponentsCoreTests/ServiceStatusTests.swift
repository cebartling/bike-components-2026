import BikeComponentsCore
import Foundation
import Testing

private let dayLength: TimeInterval = 24 * 3600

/// Midnight UTC on the day given.
private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar.gregorianUTC.date(from: DateComponents(year: year, month: month, day: day))!
}

private func kilometers(_ value: Double) -> Measurement<UnitLength> {
    Measurement(value: value, unit: .kilometers)
}

/// An interval of the measures given, which every test gives at least one of.
private func interval(
    _ distance: Measurement<UnitLength>? = nil,
    hours: Int64? = nil,
    months: Int? = nil,
) -> ServiceInterval {
    ServiceInterval(distance: distance, rideTime: hours.map { .seconds($0 * 3600) }, months: months)!
}

/// The chain tracked by `interval`, serviced at `date`: by default April 1 2026, whose month
/// runs 30 days.
private func serviced(
    _ interval: ServiceInterval,
    on date: Date = day(2026, 4, 1),
    retired: Date? = nil,
) -> ComponentHistory {
    .chain(retired: retired, interval: interval, records: [.chain(1, on: date)])
}

/// The wear of `kilometers` and `rideTime` since the interval's start.
private func ridden(_ kilometers: Double, rideTime: Duration = .zero) -> WearTotal {
    .known(Wear(distance: Measurement(value: kilometers, unit: .kilometers), movingTime: rideTime))
}

/// The status of `history` with `wear` since its interval's start, at `now`: its measures' most
/// urgent.
private func status(_ history: ComponentHistory, _ wear: WearTotal, at now: Date = day(2026, 4, 2)) -> ServiceStatus? {
    ServiceStatus(measures: MeasureProgress.measures(
        of: history,
        sinceIntervalStart: wear,
        calendar: .gregorianUTC,
        now: now,
    ))
}

/// The wear since the service, the days since it, and the status of a chain due every 1,000 km
/// or every month.
struct UrgencyRow: Sendable {
    let wear: WearTotal
    let days: Double
    let expected: ServiceStatus
}

/// ADR-0034: whether a component is due for service.
struct `Service status` {
    @Test func `a retired component has no status`() {
        let history = serviced(interval(kilometers(1000)), retired: day(2026, 4, 2))

        #expect(status(history, ridden(2000)) == nil)
    }

    @Test func `a component without an interval has no status`() {
        let history = ComponentHistory.chain(records: [.chain(1, on: day(2026, 4, 1))])

        #expect(status(history, ridden(2000)) == nil)
    }

    @Test func `a component never installed or serviced is fine`() {
        let history = ComponentHistory.chain(interval: interval(kilometers(1000), hours: 10, months: 1))

        #expect(status(history, .known(.zero), at: day(2027, 4, 1)) == .fine)
    }

    @Test(arguments: zip([0, 899.999, 900, 1000, 1000.001], [ServiceStatus.fine, .fine, .due, .due, .overdue]))
    func `a distance is due from 90% and overdue past 100%`(kilometersRidden: Double, expected: ServiceStatus) {
        #expect(status(serviced(interval(kilometers(1000))), ridden(kilometersRidden)) == expected)
    }

    /// 100 mi is 160.9344 km, so 90% of it is 144.84 km.
    @Test(arguments: zip([144, 145, 160, 161] as [Double], [ServiceStatus.fine, .due, .due, .overdue]))
    func `a distance kept in miles counts the wear in any unit`(kilometersRidden: Double, expected: ServiceStatus) {
        let history = serviced(interval(Measurement(value: 100, unit: .miles)))

        #expect(status(history, ridden(kilometersRidden)) == expected)
    }

    /// 9 hours is 32,400 s and 10 hours 36,000 s.
    @Test(arguments: zip(
        [0, 32399, 32400, 36000, 36001] as [Int64],
        [ServiceStatus.fine, .fine, .due, .due, .overdue],
    ))
    func `a ride time is due from 90% and overdue past 100%`(secondsRidden: Int64, expected: ServiceStatus) {
        #expect(status(serviced(interval(hours: 10)), ridden(0, rideTime: .seconds(secondsRidden))) == expected)
    }

    /// Serviced on April 1, so the month runs 30 days (2,592,000 s) to May 1, and 90% of it is
    /// 27 days (2,332,800 s).
    @Test(arguments: zip(
        [0, 2_332_799, 2_332_800, 2_592_000, 2_592_001] as [TimeInterval],
        [ServiceStatus.fine, .fine, .due, .due, .overdue],
    ))
    func `months are due from 90% of the time to their date and overdue past it`(
        elapsed: TimeInterval,
        expected: ServiceStatus,
    ) {
        let now = day(2026, 4, 1).addingTimeInterval(elapsed)

        #expect(status(serviced(interval(months: 1)), .known(.zero), at: now) == expected)
    }

    /// January 31 and a month is February 28 in the Gregorian calendar.
    @Test func `months count with the calendar given`() {
        let history = serviced(interval(months: 1), on: day(2026, 1, 31))

        #expect(status(history, .known(.zero), at: day(2026, 2, 28)) == .due)
        #expect(status(history, .known(.zero), at: day(2026, 2, 28).addingTimeInterval(1)) == .overdue)
    }

    @Test func `months count from the latest service on a spare`() {
        let history = ComponentHistory.chain(
            interval: interval(months: 1),
            records: [.chain(1, on: day(2026, 1, 1)), .chain(2, on: day(2026, 3, 1))],
        )

        #expect(status(history, .known(.zero), at: day(2026, 3, 20)) == .fine)
    }

    @Test func `before any service months count from the earliest installation`() {
        let history = ComponentHistory.chain(interval: interval(months: 1), [
            .chain(1, from: day(2026, 1, 1), to: day(2026, 1, 10)),
            .chain(2, on: .bikeB, from: day(2026, 3, 1), to: nil),
        ])

        #expect(status(history, .known(.zero), at: day(2026, 3, 5)) == .overdue)
    }

    @Test(arguments: [interval(kilometers(1000)), interval(hours: 10)], [MissingWear.unlinked, .notSynced])
    func `a distance or ride time is unknown while the wear is`(interval: ServiceInterval, why: MissingWear) {
        #expect(status(serviced(interval), .unknown(why)) == .unknown(why))
    }

    @Test func `months don't need the wear`() {
        let history = serviced(interval(months: 1))

        #expect(status(history, .unknown(.notSynced), at: day(2026, 4, 28)) == .due)
    }

    /// Overdue, then unknown, then due, then fine.
    @Test(arguments: [
        UrgencyRow(wear: .unknown(.unlinked), days: 31, expected: .overdue),
        UrgencyRow(wear: .unknown(.unlinked), days: 28, expected: .unknown(.unlinked)),
        UrgencyRow(wear: .unknown(.notSynced), days: 1, expected: .unknown(.notSynced)),
        UrgencyRow(wear: ridden(1001), days: 28, expected: .overdue),
        UrgencyRow(wear: ridden(900), days: 1, expected: .due),
        UrgencyRow(wear: ridden(0), days: 28, expected: .due),
        UrgencyRow(wear: ridden(0), days: 1, expected: .fine),
    ])
    func `the most urgent measure is the status`(row: UrgencyRow) {
        let history = serviced(interval(kilometers(1000), months: 1))
        let now = day(2026, 4, 1).addingTimeInterval(row.days * dayLength)

        #expect(status(history, row.wear, at: now) == row.expected)
    }
}
