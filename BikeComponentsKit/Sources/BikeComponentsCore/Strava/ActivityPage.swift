import Foundation

/// One page of activities from `RideSource`, newest first (ADR-0025).
///
/// The cursor and the end test use every activity on the page, before the cycling filter,
/// so a page with no rides still moves the cursor.
package struct ActivityPage: Sendable, Equatable {
    package let activities: [StravaActivity]
    /// The `before` this page was requested with; `nil` for the newest page.
    package let before: Date?

    /// Throws `unreadableResponse` when the page isn't sorted newest first, or holds an
    /// activity that doesn't start before the `before` it was requested with. Strava
    /// documents neither the order nor what `before` compares, so they aren't trusted.
    ///
    /// The `detail` names the request by its endpoint template, `GET /athlete/activities`,
    /// which ADR-0025 fixes for `RideSource`, so it reads like the Strava adapter's own details
    /// (ADR-0011). It changes with that template.
    package init(activities: [StravaActivity], before: Date?) throws(SourceError) {
        for (newer, older) in zip(activities, activities.dropFirst()) where newer.start < older.start {
            throw .unreadableResponse(detail: "GET /athlete/activities: not sorted newest first")
        }
        if let before, activities.contains(where: { $0.start >= before }) {
            throw .unreadableResponse(detail: "GET /athlete/activities: start not before the cursor")
        }
        self.activities = activities
        self.before = before
    }

    /// The activities the app keeps, in page order.
    package var rides: [StravaActivity] {
        activities.filter(\.isRide)
    }

    /// The start of the oldest activity on the page.
    package var oldestStart: Date? {
        activities.last?.start
    }

    /// The `before` for the next request: one second after the oldest start. A ride saved
    /// during a sync can't shift it (page numbers would), and activities sharing that second
    /// are fetched again, which the upsert by activity ID absorbs.
    ///
    /// This relies on fewer than a page's worth of activities sharing one second. A full page
    /// that all starts in one second wouldn't move the cursor, so the next page would hold only
    /// that second, end the sync, and leave older activities unfetched. At 200 a page it can't
    /// happen in practice, so it isn't handled.
    ///
    /// It is whole epoch seconds, as Strava's `before` is, so the bound the page is checked
    /// against is the one Strava applies.
    package var nextBefore: Date? {
        oldestStart.map { Date(timeIntervalSince1970: $0.timeIntervalSince1970.rounded(.down) + 1) }
    }

    /// Whether this page ends the sync: it is empty, or it holds only the second before its
    /// `before`, the overlap with the previous page. It needs nothing but the page, so the first
    /// page after a resume, which has only its saved `before`, is judged the same way. A short
    /// page doesn't end it, because Strava's `per_page` maximum is undocumented.
    package var endsSync: Bool {
        guard let before else { return activities.isEmpty }
        let overlapSecond = before.addingTimeInterval(-1)
        return !activities.contains { $0.start < overlapSecond }
    }
}
