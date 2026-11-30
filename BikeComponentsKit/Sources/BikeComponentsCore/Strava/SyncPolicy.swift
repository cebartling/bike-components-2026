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
    case none
    /// Start a new sync.
    case sync
    /// Carry on with the interrupted one.
    case resume
    /// Show the time a known rate limit resets, without a request.
    case showReset(Date)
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

    /// Whether an interrupted sync is still young enough to resume. An older one starts again.
    package static func canResume(_ inProgress: SyncState.InProgress, now: Date) -> Bool {
        now.timeIntervalSince(inProgress.startedAt) < resumeWindow
    }

    /// What to do when `trigger` fires. Only a connected device syncs. `pausedUntil` is the
    /// reset time of a sync paused by a daily limit.
    package static func decide(
        trigger: SyncTrigger,
        status: ConnectionStatus,
        state: SyncState,
        pausedUntil: Date?,
        now: Date,
    ) -> SyncDecision {
        guard status == .connected else { return .none }
        if let pausedUntil, pausedUntil > now {
            return trigger == .syncNow ? .showReset(pausedUntil) : .none
        }
        if let inProgress = state.inProgress, canResume(inProgress, now: now) {
            return .resume
        }
        switch trigger {
        case .syncNow:
            return .sync
        case .becameActive:
            guard let last = state.lastCompletedSync else { return .sync }
            return now.timeIntervalSince(last) > staleAfter ? .sync : .none
        }
    }

    /// What to do when Strava says the rate limit resets at `resetsAt`.
    package static func afterRateLimit(resetsAt: Date, now: Date) -> RateLimitDecision {
        resetsAt.timeIntervalSince(now) <= longestWait ? .wait(until: resetsAt) : .pause(resumesAfter: resetsAt)
    }
}
