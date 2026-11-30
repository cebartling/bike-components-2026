import Foundation

/// Per-device state of the Strava sync, kept in the cache and never in the synced store
/// (ADR-0009, ADR-0024, ADR-0025).
package struct SyncState: Sendable, Equatable {
    /// A sync that started and hasn't completed.
    package struct InProgress: Sendable, Equatable {
        package let startedAt: Date
        /// Where the next page starts (`before`); `nil` until the first page is saved.
        package let resumeBefore: Date?

        package init(startedAt: Date, resumeBefore: Date?) {
            self.startedAt = startedAt
            self.resumeBefore = resumeBefore
        }
    }

    package let lastCompletedSync: Date?
    package let inProgress: InProgress?

    package init(lastCompletedSync: Date?, inProgress: InProgress?) {
        self.lastCompletedSync = lastCompletedSync
        self.inProgress = inProgress
    }
}
