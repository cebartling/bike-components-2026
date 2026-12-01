import BikeComponentsCore
import Foundation
import Observation

/// Runs the Strava sync for the whole app (ADR-0025). Built once by the composition root and
/// kept in `AppModels`. Core's `SyncPolicy` decides when to sync; this model applies it.
@Observable
public final class SyncModel {
    /// What the sync is doing, for the sync status a screen shows.
    enum Activity: Equatable {
        case idle
        case syncing(ridesSaved: Int)
        /// Waiting out a rate limit that resets at `until`.
        case waiting(until: Date)
        /// Stopped with its progress saved; the next trigger after `resumesAfter` carries on.
        case paused(SourceError, resumesAfter: Date?)
    }

    private(set) var activity = Activity.idle
    /// When the last completed sync started, as the cache records it.
    private(set) var lastCompletedSync: Date?
    /// Why the last sync failed, cleared by the next one that completes. Never a cancellation.
    private(set) var failure: SyncError?
    /// Incremented after every saved page, completed sync and deleted cache, so screens showing
    /// Strava data reload with `.task(id:)` (ADR-0008).
    private(set) var savedChanges = 0

    private let connection: any SourceConnection
    private let cache: any StravaCache
    private let sync: SyncStrava
    private let now: () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    /// A sync that stopped with `.paused` and hasn't carried on yet.
    private var pause: SyncPause?
    /// The work running now, so leaving the foreground can cancel a rate-limit wait.
    private var work: Task<Void, Never>?

    public init(
        connection: any SourceConnection,
        bikes: any BikeSource,
        rides: any RideSource,
        cache: any StravaCache,
        now: @escaping () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
    ) {
        self.connection = connection
        self.cache = cache
        sync = SyncStrava(bikes: bikes, rides: rides, cache: cache)
        self.now = now
        self.sleep = sleep
    }

    /// At launch and whenever the app becomes active: purges, then syncs when one is due.
    func appBecameActive() async {
        await request(.becameActive)
    }

    /// The user asked for a sync: syncs at once, unless a known rate limit reset is still ahead.
    func syncNow() async {
        await request(.syncNow)
    }

    /// Leaving the foreground cancels a rate-limit wait (ADR-0025); the sync pauses until the
    /// reset. A sync between requests carries on.
    func appLeftForeground() {
        if case .waiting = activity {
            work?.cancel()
        }
    }

    private func request(_ trigger: SyncTrigger) async {
        // ADR-0008's app-wide exception: the work runs in a task the model keeps, so a screen
        // going away never cancels a sync, and leaving the foreground can cancel a wait.
        let task = Task { await perform(trigger) }
        work = task
        await task.value
    }

    private func perform(_ trigger: SyncTrigger) async {
        let state: SyncState
        do throws(RepositoryError) {
            if trigger == .becameActive {
                try await cache.purge(olderThan: SyncPolicy.purgeCutoff(now: now()))
            }
            state = try await cache.load().state
        } catch {
            failure = .repository(error)
            return
        }
        lastCompletedSync = state.lastCompletedSync
        let status = await connection.status()
        switch SyncPolicy.decide(trigger: trigger, status: status, state: state, pause: pause, now: now()) {
        case .skip, .showReset:
            // A known reset is already in `activity`, from the pause that set it.
            return
        case .sync, .resume:
            await run()
        }
    }

    /// Runs `SyncStrava`, which resumes an interrupted sync itself, and keeps its outcome. A rate
    /// limit that resets soon is waited out, then the sync carries on (`SyncPolicy.afterRateLimit`).
    private func run() async {
        while true {
            activity = .syncing(ridesSaved: 0)
            let outcome: SyncOutcome
            do throws(SyncError) {
                outcome = try await sync.run(now: now()) { ridesSaved in
                    await self.savedPage(ridesSaved: ridesSaved)
                }
            } catch {
                activity = .idle
                keep(error)
                return
            }
            switch outcome {
            case let .completed(startedAt):
                lastCompletedSync = startedAt
                pause = nil
                failure = nil
                savedChanges += 1
                activity = .idle
                return
            case let .paused(reason):
                guard case let .rateLimited(resetsAt) = reason else {
                    paused(reason, resumesAfter: nil)
                    return
                }
                switch SyncPolicy.afterRateLimit(resetsAt: resetsAt, now: now()) {
                case let .pause(resumesAfter):
                    paused(reason, resumesAfter: resumesAfter)
                    return
                case let .wait(until):
                    activity = .waiting(until: until)
                    do {
                        try await sleep(.seconds(max(0, until.timeIntervalSince(now()))))
                    } catch {
                        // Cancelled: the app left the foreground.
                        paused(reason, resumesAfter: until)
                        return
                    }
                }
            }
        }
    }

    private func paused(_ reason: SourceError, resumesAfter: Date?) {
        pause = SyncPause(resumesAfter: resumesAfter)
        activity = .paused(reason, resumesAfter: resumesAfter)
    }

    private func savedPage(ridesSaved: Int) {
        activity = .syncing(ridesSaved: ridesSaved)
        savedChanges += 1
    }

    /// A cancellation is no failure (ADR-0011). Refused tokens deleted the cache (ADR-0024), so
    /// screens reload to show that a sync is needed.
    private func keep(_ error: SyncError) {
        switch error {
        case .cancelled, .source(.cancelled):
            return
        case .source(.authorizationRejected):
            lastCompletedSync = nil
            savedChanges += 1
        case .source, .repository:
            break
        }
        failure = error
    }
}
