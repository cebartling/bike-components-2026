import BikeComponentsCore
import Foundation
import Observation

/// Runs the Strava sync for the whole app (ADR-0025). Built once by the composition root and
/// kept in `AppModels`. Core's `SyncPolicy` decides when to sync; this model applies it.
///
/// It is the one-at-a-time guard ADR-0007 and ADR-0009 ask for: one piece of work runs at a
/// time, and requests of the same kind that arrive meanwhile combine into one run after it. A
/// disconnect runs first (ADR-0025), then connects, then a sync. Reconciliation and bike linking
/// join with #4.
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

    /// A connect waiting for the work before it.
    private struct PendingConnect {
        let callback: URL
        let request: AuthorizationRequest
        let waiter: CheckedContinuation<ConnectOutcome, Never>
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
    private let disconnection: DisconnectStrava
    private let now: () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    /// A sync that stopped with `.paused` and hasn't carried on yet.
    private var pause: SyncPause?
    /// The `failure` a cache read set, which the next successful read clears.
    private var readFailure: SyncError?
    /// The rides the current run has reported saved, shown again when it carries on after a wait.
    private var ridesSaved = 0
    /// Whether the app is in the foreground, where alone a rate-limit wait runs (ADR-0025). The
    /// model is built while the app launches in the foreground.
    private var inForeground = true
    /// The sync running now, so leaving the foreground can cancel its wait and a disconnect can
    /// stop it.
    private var running: Task<Void, Never>?
    /// Sync requests waiting for the work before them, combined into one run.
    private var pendingSync: (trigger: SyncTrigger, waiters: [CheckedContinuation<Void, Never>])?
    /// Disconnect requests waiting to run, and then those that joined the one running.
    private var pendingDisconnect: [CheckedContinuation<DisconnectResult, Never>]?
    private var disconnecting: [CheckedContinuation<DisconnectResult, Never>]?
    /// Connects waiting to run, in the order asked. Each callback is its own, so they never combine.
    private var pendingConnects: [PendingConnect] = []
    /// Runs the waiting work, one piece at a time; `nil` when there is none.
    private var worker: Task<Void, Never>?

    typealias DisconnectResult = Result<DisconnectOutcome, DisconnectError>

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
        disconnection = DisconnectStrava(connection: connection, cache: cache)
        self.now = now
        self.sleep = sleep
    }

    /// At launch and whenever the app becomes active: purges, then syncs when one is due.
    func appBecameActive() async {
        inForeground = true
        await request(.becameActive)
    }

    /// The user asked for a sync: syncs at once, unless a known rate limit reset is still ahead.
    func syncNow() async {
        await request(.syncNow)
    }

    /// Leaving the foreground cancels a rate-limit wait (ADR-0025); the sync pauses until the
    /// reset. A sync between requests carries on.
    func appLeftForeground() {
        inForeground = false
        if case .waiting = activity {
            running?.cancel()
        }
    }

    /// Disconnects this device from Strava (ADR-0025), and returns how it ended. It stops a sync
    /// or rate-limit wait that is running (its saved progress stays, about to be deleted), drops
    /// the syncs and connects waiting, and runs next. A connect already running finishes first.
    /// A disconnect asked for while one waits or runs joins it.
    func disconnect() async -> DisconnectResult {
        await withCheckedContinuation { waiter in
            if disconnecting != nil {
                disconnecting?.append(waiter)
                return
            }
            pendingDisconnect = (pendingDisconnect ?? []) + [waiter]
            pendingSync?.waiters.forEach { $0.resume() }
            pendingSync = nil
            pendingConnects.forEach { $0.waiter.resume(returning: .dropped) }
            pendingConnects = []
            running?.cancel()
            startWorker()
        }
    }

    /// Connects this device with the sign-in's callback (ADR-0025), after the work before it,
    /// and on success asks for a sync without waiting for it. Dropped while a disconnect waits or
    /// runs: its token deletion would undo the connect, or the connect its disconnect.
    ///
    /// A running sync, rate-limit wait included, finishes first. Only a `.connected` device
    /// syncs, and the connect sheet is offered only to one that isn't (`.notConnected` or
    /// `.needsReconnect`), so a connect never waits for one; a screen offering Connect while
    /// connected would make it wait up to 15 minutes.
    func connect(callback: URL, request: AuthorizationRequest) async -> ConnectOutcome {
        guard pendingDisconnect == nil, disconnecting == nil else {
            return .dropped
        }
        return await withCheckedContinuation { waiter in
            pendingConnects.append(PendingConnect(callback: callback, request: request, waiter: waiter))
            startWorker()
        }
    }

    /// Returns when the run this request joined has ended, at once when it is dropped.
    private func request(_ trigger: SyncTrigger) async {
        // A sync asked for while a disconnect waits or runs is dropped: it would run without
        // tokens or refill the cache being deleted (ADR-0025).
        guard pendingDisconnect == nil, disconnecting == nil else {
            return
        }
        await withCheckedContinuation { waiter in
            enqueueSync(trigger, waiter: waiter)
            startWorker()
        }
    }

    /// Adds a sync to the one waiting, or makes it the one waiting. `waiter` is `nil` when no
    /// caller waits for the run.
    private func enqueueSync(_ trigger: SyncTrigger, waiter: CheckedContinuation<Void, Never>?) {
        let waiters = waiter.map { [$0] } ?? []
        if var pending = pendingSync {
            // A sync asked for outranks a check on becoming active.
            if trigger == .syncNow {
                pending.trigger = .syncNow
            }
            pending.waiters += waiters
            pendingSync = pending
        } else {
            pendingSync = (trigger, waiters)
        }
    }

    private func startWorker() {
        guard worker == nil else {
            return
        }
        // ADR-0008's app-wide exception: the work runs in a task the model keeps, so a screen
        // going away never cancels a sync or a disconnect.
        worker = Task { await work() }
    }

    /// Runs the waiting work, a disconnect before a connect before a sync, until none is left.
    private func work() async {
        while true {
            if let waiters = pendingDisconnect {
                pendingDisconnect = nil
                disconnecting = waiters
                let result = await runDisconnect()
                let joined = disconnecting ?? []
                disconnecting = nil
                joined.forEach { $0.resume(returning: result) }
            } else if !pendingConnects.isEmpty {
                let pending = pendingConnects.removeFirst()
                await pending.waiter.resume(returning: runConnect(callback: pending.callback, request: pending.request))
            } else if let pending = pendingSync {
                pendingSync = nil
                // A task of its own, so leaving the foreground or a disconnect cancels the sync
                // and nothing else.
                let task = Task { await perform(pending.trigger) }
                running = task
                await task.value
                running = nil
                pending.waiters.forEach { $0.resume() }
            } else {
                worker = nil
                return
            }
        }
    }

    /// Runs `SourceConnection.connect`, then asks for a sync that nobody waits for, so the connect
    /// sheet closes at once (ADR-0025).
    private func runConnect(callback: URL, request: AuthorizationRequest) async -> ConnectOutcome {
        do throws(SourceError) {
            try await connection.connect(callback: callback, request: request)
        } catch {
            return .failed(error)
        }
        // New tokens: a failure that said the old ones were refused or gone no longer holds, and
        // the reconnect prompt it shows goes away (ADR-0024).
        if failure == .source(.authorizationRejected) || failure == .source(.notConnected) {
            failure = nil
        }
        // A disconnect asked for while this connect ran drops the sync, as it drops any other.
        if pendingDisconnect == nil {
            enqueueSync(.syncNow, waiter: nil)
        }
        return .connected
    }

    /// Runs `DisconnectStrava`. Whatever it deleted, a later sync starts from the cache as it now
    /// is, and screens reload; a failure is the caller's to show.
    private func runDisconnect() async -> DisconnectResult {
        let result: DisconnectResult
        do throws(DisconnectError) {
            result = try await .success(disconnection.run())
        } catch {
            result = .failure(error)
        }
        switch result {
        case .success:
            pause = nil
            activity = .idle
            failure = nil
        case .failure(.source):
            // Deleting the tokens failed, after the cache was deleted. (A cancelled revoke, which
            // deletes nothing, can't happen here: nothing cancels the worker.)
            pause = nil
            activity = .idle
        case .failure(.repository):
            // The cache and tokens are as they were, a pause and its reset included.
            break
        }
        await reloadLastCompletedSync()
        savedChanges += 1
        return result
    }

    private func reloadLastCompletedSync() async {
        do throws(RepositoryError) {
            lastCompletedSync = try await cache.load().state.lastCompletedSync
        } catch {
            failure = .repository(error)
            readFailure = failure
            return
        }
        cacheRead()
    }

    /// The cache read: a failure an earlier read set no longer holds.
    private func cacheRead() {
        if let readFailure, failure == readFailure {
            failure = nil
        }
        readFailure = nil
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
            readFailure = failure
            return
        }
        cacheRead()
        lastCompletedSync = state.lastCompletedSync
        let status = await connection.status()
        switch SyncPolicy.decide(trigger: trigger, status: status, state: state, pause: pause, now: now()) {
        case .skip, .showReset:
            // A known reset is already in `activity`, from the pause that set it.
            return
        case .sync, .resume:
            await run()
        case let .wait(until):
            // A paused sync whose reset is now near: a wait cancelled by leaving the foreground,
            // or a daily reset that has come within 15 minutes.
            if await waitOut(until, reason: .rateLimited(resetsAt: until)) {
                await run()
            }
        }
    }
}

// MARK: Running a sync

extension SyncModel {
    /// Runs `SyncStrava`, which resumes an interrupted sync itself, and keeps its outcome. A rate
    /// limit that resets soon is waited out, then the sync carries on (`SyncPolicy.afterRateLimit`).
    private func run() async {
        // A paused sync carries on now; `paused(_:resumesAfter:)` records it again if it stops.
        pause = nil
        ridesSaved = 0
        while true {
            activity = .syncing(ridesSaved: ridesSaved)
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
                    guard await waitOut(until, reason: reason) else {
                        return
                    }
                }
            }
        }
    }

    /// Waits until `until` in `.waiting`, and answers whether the sync carries on. Leaving the
    /// foreground cancels the wait, or lands just after it ended: the sync then pauses until
    /// `until` for `reason`. So does a wait that would start in the background, such as a request
    /// queued behind a wait that leaving the foreground cancelled.
    private func waitOut(_ until: Date, reason: SourceError) async -> Bool {
        guard inForeground else {
            paused(reason, resumesAfter: until)
            return false
        }
        activity = .waiting(until: until)
        let left: Bool
        do {
            try await sleep(.seconds(max(0, until.timeIntervalSince(now()))))
            left = Task.isCancelled
        } catch {
            left = true
        }
        if left {
            paused(reason, resumesAfter: until)
        }
        return !left
    }

    private func paused(_ reason: SourceError, resumesAfter: Date?) {
        pause = SyncPause(resumesAfter: resumesAfter)
        activity = .paused(reason, resumesAfter: resumesAfter)
    }

    private func savedPage(ridesSaved: Int) {
        self.ridesSaved = ridesSaved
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
