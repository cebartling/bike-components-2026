import Foundation

/// What caused the app to consider a sync.
package enum SyncTrigger: Sendable, Equatable {
    /// The app launched or came to the foreground.
    case becameActive
    /// The user asked for a sync.
    case syncNow
}

/// What the app does about a sync trigger.
package enum SyncDecision: Sendable, Equatable {
    /// Do nothing. Not `none`, which would read as `Optional.none` in a `SyncDecision?`.
    case skip
    /// Start a new sync.
    case sync
    /// Carry on with the interrupted one.
    case resume
    /// Show the time a known rate limit resets, without a request.
    case showReset(Date)
    /// Wait for a known rate limit reset that is near, then carry on.
    case wait(until: Date)
}

/// A sync that stopped with `.paused` and hasn't carried on yet. It may have saved nothing,
/// so the cache has no `inProgress` for it.
package struct SyncPause: Sendable, Equatable {
    /// When the rate limit resets: a daily limit, or a near reset whose wait was cancelled by
    /// leaving the foreground. `nil` for a pause with nothing to wait for (offline, unavailable).
    package let resumesAfter: Date?

    package init(resumesAfter: Date?) {
        self.resumesAfter = resumesAfter
    }
}

/// What a sync does after Strava answers `429`.
package enum RateLimitDecision: Sendable, Equatable {
    /// Wait until `until`, then carry on.
    case wait(until: Date)
    /// Stop with progress saved; carry on after `resumesAfter`.
    case pause(resumesAfter: Date)
}

/// The sync's timing rules as pure functions, so they are tested in Core and the app-wide
/// model only applies their answers (ADR-0025, ADR-0012).
package enum SyncPolicy {
    /// ADR-0024: synced data is refreshed when the last completed sync is over 24 hours old.
    private static let staleAfter: TimeInterval = 24 * 3600
    /// ADR-0025: an interrupted sync that started under 24 hours ago is resumed.
    private static let resumeWindow: TimeInterval = 24 * 3600
    /// ADR-0025: a reset up to 15 minutes ahead is waited out; a later one (the daily limit) pauses.
    private static let longestWait: TimeInterval = 15 * 60
    /// ADR-0024: Strava data no sync has seen for 7 days is deleted.
    private static let keepFor: TimeInterval = 7 * 24 * 3600
    /// ADR-0024: cached Strava data is shown for 48 hours after the last completed sync.
    private static let shownFor: TimeInterval = 48 * 3600

    /// Whether screens show cached bikes, rides and wear, whatever each item's `seenBy`
    /// (ADR-0025). Otherwise they say a sync is needed.
    package static func showsCachedData(lastCompletedSync: Date?, now: Date) -> Bool {
        guard let lastCompletedSync else { return false }
        return now.timeIntervalSince(lastCompletedSync) < shownFor
    }

    /// The cutoff for `StravaCache.purge(olderThan:)`.
    package static func purgeCutoff(now: Date) -> Date {
        now.addingTimeInterval(-keepFor)
    }

    /// Whether an interrupted sync is still young enough to resume. An older one starts again.
    package static func canResume(_ inProgress: SyncState.InProgress, now: Date) -> Bool {
        now.timeIntervalSince(inProgress.startedAt) < resumeWindow
    }

    /// What to do when `trigger` fires. Only a connected device syncs. `pause` is a sync that
    /// stopped with `.paused`: while its reset is ahead nothing is requested, a reset within the
    /// 15 minutes `afterRateLimit` waits for is waited out again (a wait cancelled by leaving the
    /// foreground), and once it has passed (or there is none) the sync carries on, whatever the
    /// 24-hour rule says.
    package static func decide(
        trigger: SyncTrigger,
        status: ConnectionStatus,
        state: SyncState,
        pause: SyncPause?,
        now: Date,
    ) -> SyncDecision {
        guard status == .connected else { return .skip }
        if let reset = pause?.resumesAfter, reset > now {
            if case .wait = afterRateLimit(resetsAt: reset, now: now) {
                return .wait(until: reset)
            }
            return trigger == .syncNow ? .showReset(reset) : .skip
        }
        if let inProgress = state.inProgress, canResume(inProgress, now: now) {
            return .resume
        }
        if pause != nil {
            return .sync
        }
        switch trigger {
        case .syncNow:
            return .sync
        case .becameActive:
            guard let last = state.lastCompletedSync else { return .sync }
            return now.timeIntervalSince(last) > staleAfter ? .sync : .skip
        }
    }

    /// What to do when Strava says the rate limit resets at `resetsAt`.
    package static func afterRateLimit(resetsAt: Date, now: Date) -> RateLimitDecision {
        resetsAt.timeIntervalSince(now) <= longestWait ? .wait(until: resetsAt) : .pause(resumesAfter: resetsAt)
    }
}
