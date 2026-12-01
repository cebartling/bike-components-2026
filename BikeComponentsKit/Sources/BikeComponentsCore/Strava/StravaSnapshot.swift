import Foundation

/// What the Strava cache holds: the bikes and rides, each with the latest sync that saved
/// it, and the per-device sync state (ADR-0024, ADR-0025).
///
/// Its mutating methods are the cache's rules. `StravaCache` implementations apply them, so
/// the rules are tested here and not in each adapter.
public struct StravaSnapshot: Sendable, Equatable {
    /// A cached value and the start of the latest sync, completed or still running, that saved it.
    package struct Cached<Value: Sendable & Equatable>: Sendable, Equatable {
        package let value: Value
        package let seenBy: Date

        package init(value: Value, seenBy: Date) {
            self.value = value
            self.seenBy = seenBy
        }
    }

    /// Keyed by gear ID.
    package private(set) var bikes: [String: Cached<StravaBike>]
    /// Keyed by activity ID.
    package private(set) var rides: [String: Cached<StravaActivity>]
    package private(set) var state: SyncState

    package static let empty = StravaSnapshot(
        bikes: [:],
        rides: [:],
        state: SyncState(lastCompletedSync: nil, inProgress: nil),
    )

    /// A snapshot as a cache stored it, for an implementation that reads it back.
    package init(bikes: [String: Cached<StravaBike>], rides: [String: Cached<StravaActivity>], state: SyncState) {
        self.bikes = bikes
        self.rides = rides
        self.state = state
    }

    /// Upserts `bikes` by gear ID. A new sync saves its bikes first, so this starts the sync
    /// `seenBy` with no resume point: an interruption before its first page resumes from the newest ride.
    package mutating func saveBikes(_ bikes: [StravaBike], seenBy: Date) {
        for bike in bikes {
            self.bikes[bike.gearID] = Cached(value: bike, seenBy: seenBy)
        }
        state = SyncState(
            lastCompletedSync: state.lastCompletedSync,
            inProgress: SyncState.InProgress(startedAt: seenBy, resumeBefore: nil),
        )
    }

    /// Upserts one page of `rides` by activity ID and records where the next page starts,
    /// as one write (ADR-0025).
    package mutating func saveRides(_ rides: [StravaActivity], seenBy: Date, resumeBefore: Date) {
        for ride in rides {
            self.rides[ride.id] = Cached(value: ride, seenBy: seenBy)
        }
        state = SyncState(
            lastCompletedSync: state.lastCompletedSync,
            inProgress: SyncState.InProgress(startedAt: seenBy, resumeBefore: resumeBefore),
        )
    }

    /// Removes everything the sync that started at `startedAt` didn't save, records it as
    /// the last completed sync and clears the resume point (ADR-0024).
    package mutating func completeSync(startedAt: Date) {
        bikes = bikes.filter { $0.value.seenBy >= startedAt }
        rides = rides.filter { $0.value.seenBy >= startedAt }
        state = SyncState(lastCompletedSync: startedAt, inProgress: nil)
    }

    /// Removes everything no sync has saved since `cutoff` (ADR-0024's 7 days:
    /// `SyncPolicy.purgeCutoff(now:)`). The sync state stays.
    package mutating func purge(olderThan cutoff: Date) {
        bikes = bikes.filter { $0.value.seenBy >= cutoff }
        rides = rides.filter { $0.value.seenBy >= cutoff }
    }
}
