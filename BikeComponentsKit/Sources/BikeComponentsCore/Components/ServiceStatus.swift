import Foundation

/// Whether a component is due for service: its most urgent measure (ADR-0034). Views word and
/// color each case through one mapping (ADR-0019).
package enum ServiceStatus: Sendable, Equatable {
    case fine
    /// At 90% of a measure or more.
    case due
    /// Past 100% of a measure.
    case overdue
    /// A distance or ride-time measure needs the wear since the interval's start, which isn't known.
    case unknown(MissingWear)

    /// `nil` for a retired component or one without an interval. `wear` is the wear since
    /// `history.intervalStart`. Months count with `calendar`, whether or not the component is on
    /// a bike. A component never installed or serviced hasn't started its interval, and is fine.
    package init?(_ history: ComponentHistory, sinceIntervalStart wear: WearTotal, calendar: Calendar, now: Date) {
        let component = history.component
        guard component.retired == nil, let interval = component.interval else { return nil }
        let measures: [ServiceStatus?] = [
            interval.distance.map { distance in
                Self.measure(wear) { $0.distance.converted(to: .meters).value / distance.converted(to: .meters).value }
            },
            interval.rideTime.map { rideTime in
                Self.measure(wear) { $0.movingTime / rideTime }
            },
            interval.months.map { months in
                Self.measure(months: months, from: history.intervalStart, calendar: calendar, now: now)
            },
        ]
        // An interval has at least one measure, and every status is at least as urgent as fine.
        self = measures.compactMap(\.self).reduce(.fine) { $1.urgency > $0.urgency ? $1 : $0 }
    }

    /// Due from 90% of a measure, overdue past 100%.
    private init(share: Double) {
        self = if share > 1 {
            .overdue
        } else if share >= 0.9 {
            .due
        } else {
            .fine
        }
    }

    /// Overdue, then unknown, then due, then fine: an overdue calendar measure shows even when the
    /// wear isn't known, and unknown wear hides a measure that is only due.
    private var urgency: Int {
        switch self {
        case .fine: 0
        case .due: 1
        case .unknown: 2
        case .overdue: 3
        }
    }

    /// A distance or ride-time measure, of which the wear has used `share`.
    private static func measure(_ wear: WearTotal, share: (Wear) -> Double) -> ServiceStatus {
        switch wear {
        case let .known(wear): ServiceStatus(share: share(wear))
        case let .unknown(why): .unknown(why)
        }
    }

    /// A months measure: the share of the time from the interval's start to that many months later.
    private static func measure(months: Int, from start: Date?, calendar: Calendar, now: Date) -> ServiceStatus {
        guard let start else { return .fine }
        // Only a date past the calendar's range has none that many months later: far from due.
        guard let end = calendar.date(byAdding: .month, value: months, to: start) else { return .fine }
        return ServiceStatus(share: now.timeIntervalSince(start) / end.timeIntervalSince(start))
    }
}
