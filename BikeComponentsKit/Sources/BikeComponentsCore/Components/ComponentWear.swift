import Foundation

/// What screens show of a component's wear and service (ADR-0034), so no model repeats the
/// lookup: the status counts the wear since the interval's start.
package struct ComponentWear: Sendable, Equatable {
    /// Over every installation.
    package let lifetime: WearTotal
    /// Since `ComponentHistory.intervalStart`: what the interval's distance and ride time count.
    package let sinceIntervalStart: WearTotal
    /// Each measure of the interval, counted from its start: none for a retired component or one
    /// without an interval.
    package let measures: [MeasureProgress]
    /// The most urgent measure: `nil` for a retired component or one without an interval.
    package let status: ServiceStatus?

    /// `bikes` give each installation's bike its current gear ID, `snapshot` the cached rides
    /// shown under `SyncPolicy.showsCachedData` at `now`, and `calendar` an interval's months.
    package init(_ history: ComponentHistory, bikes: [Bike], snapshot: StravaSnapshot, calendar: Calendar, now: Date) {
        lifetime = WearTotal(history, since: nil, bikes: bikes, snapshot: snapshot, now: now)
        sinceIntervalStart = WearTotal(
            history,
            since: history.intervalStart,
            bikes: bikes,
            snapshot: snapshot,
            now: now,
        )
        measures = MeasureProgress.measures(
            of: history,
            sinceIntervalStart: sinceIntervalStart,
            calendar: calendar,
            now: now,
        )
        status = ServiceStatus(measures: measures)
    }
}
