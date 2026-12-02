import BikeComponentsCore
import Foundation

extension SyncModel {
    /// What the sync is doing, for the sync status a screen shows.
    enum Activity: Equatable {
        case idle
        case syncing(ridesSaved: Int)
        /// Waiting out a rate limit that resets at `until`.
        case waiting(until: Date)
        /// Stopped with its progress saved; the next trigger after `resumesAfter` carries on.
        case paused(SourceError, resumesAfter: Date?)
    }
}
