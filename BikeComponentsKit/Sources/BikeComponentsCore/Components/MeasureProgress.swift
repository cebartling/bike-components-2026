import Foundation

/// How far one measure of a component's interval has run since the interval's start (ADR-0034):
/// the component's screen shows each, and the component's status is the most urgent.
package struct MeasureProgress: Sendable, Equatable {
    package enum Measure: Sendable, Equatable {
        /// The interval's distance, and the distance ridden since its start: `nil` while the wear
        /// isn't known.
        case distance(Measurement<UnitLength>, ridden: Measurement<UnitLength>?)
        /// The interval's ride time, and the moving time since its start: `nil` while the wear
        /// isn't known.
        case rideTime(Duration, ridden: Duration?)
        /// The interval's months, and when they run out: `nil` before the interval starts.
        case months(Int, ends: Date?)
    }

    package let measure: Measure
    /// The share of the measure used: 1 at the measure itself, more past it. `nil` while the wear
    /// a distance or ride time needs isn't known.
    package let share: Double?
    /// Due from 90%, overdue past 100%, or unknown with why the wear isn't known.
    package let status: ServiceStatus

    package init(measure: Measure, share: Double?, status: ServiceStatus) {
        self.measure = measure
        self.share = share
        self.status = status
    }
}

package extension MeasureProgress {
    /// Each measure of `history`'s interval, in the order distance, ride time, months: none for a
    /// retired component or one without an interval. `wear` is the wear since
    /// `history.intervalStart`. Months count with `calendar`, whether or not the component is on a
    /// bike. A component never installed or serviced hasn't started its interval: nothing is used.
    static func measures(
        of history: ComponentHistory,
        sinceIntervalStart wear: WearTotal,
        calendar: Calendar,
        now: Date,
    ) -> [MeasureProgress] {
        let component = history.component
        guard component.retired == nil, let interval = component.interval else { return [] }
        return [
            interval.distance.map { distance in
                worn(
                    wear,
                    share: { $0.distance.converted(to: .meters).value / distance.converted(to: .meters).value },
                    measure: { .distance(distance, ridden: $0?.distance) },
                )
            },
            interval.rideTime.map { rideTime in
                worn(
                    wear,
                    share: { $0.movingTime / rideTime },
                    measure: { .rideTime(rideTime, ridden: $0?.movingTime) },
                )
            },
            interval.months.map { months in
                Self.months(months, from: history.intervalStart, calendar: calendar, now: now)
            },
        ].compactMap(\.self)
    }

    /// A distance or ride-time measure, of which the wear has used `share`, shown as `measure`.
    private static func worn(
        _ wear: WearTotal,
        share: (Wear) -> Double,
        measure: (Wear?) -> Measure,
    ) -> MeasureProgress {
        switch wear {
        case let .known(wear):
            let used = share(wear)
            return MeasureProgress(measure: measure(wear), share: used, status: ServiceStatus(share: used))
        case let .unknown(why):
            return MeasureProgress(measure: measure(nil), share: nil, status: .unknown(why))
        }
    }

    /// A months measure: the share of the time from the interval's start to that many months later.
    private static func months(_ months: Int, from start: Date?, calendar: Calendar, now: Date) -> MeasureProgress {
        // Before the interval starts, and for a start whose months run past the calendar's range
        // (far from due), nothing is used.
        guard let start, let end = calendar.date(byAdding: .month, value: months, to: start) else {
            return MeasureProgress(measure: .months(months, ends: nil), share: 0, status: .fine)
        }
        let used = now.timeIntervalSince(start) / end.timeIntervalSince(start)
        return MeasureProgress(measure: .months(months, ends: end), share: used, status: ServiceStatus(share: used))
    }
}
