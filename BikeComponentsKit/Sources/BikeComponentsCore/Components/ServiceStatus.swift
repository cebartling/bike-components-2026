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

    /// The most urgent of a component's `measures` (`MeasureProgress.measures(of:…)`): `nil` without
    /// any, for a retired component or one without an interval.
    package init?(measures: [MeasureProgress]) {
        guard !measures.isEmpty else { return nil }
        // Every status is at least as urgent as fine.
        self = measures.map(\.status).reduce(.fine) { $1.urgency > $0.urgency ? $1 : $0 }
    }

    /// Due from 90% of a measure, overdue past 100%.
    init(share: Double) {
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
}
