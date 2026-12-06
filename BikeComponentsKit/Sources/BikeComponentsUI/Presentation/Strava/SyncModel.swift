import BikeComponentsCore
import Foundation
import Observation

/// Runs the Strava sync for the whole app (ADR-0025). Built once by the composition root and
/// kept in `AppModels`. Core's `SyncPolicy` decides when to sync; this model applies it.
///
/// It is the one-at-a-time guard ADR-0007 and ADR-0009 ask for: one piece of work runs at a
/// time. Sync requests that arrive meanwhile combine into one run after it, and so do
/// disconnects; connects and bike links each run on their own, in the order asked. A
/// disconnect runs first (ADR-0025), then connects, then bike links, then a sync. Bike
/// reconciliation runs as part of becoming active and of every sync.
@Observable
public final class SyncModel {
    private(set) var activity = Activity.idle
    /// When the last completed sync started, as the cache records it.
    private(set) var lastCompletedSync: Date?
    /// Why the last sync failed, cleared by the next one that completes. Never a cancellation.
    private(set) var failure: SyncError?
    /// Incremented after every saved page, completed sync, deleted cache, linked bike and merge
    /// on becoming active, so screens showing Strava data or bikes reload with `.task(id:)`
    /// (ADR-0008).
    private(set) var savedChanges = 0

    private let connection: any SourceConnection
    private let cache: any StravaCache
    private let reconciliation: ReconcileBikes
    private let sync: SyncStrava
    private let disconnection: DisconnectStrava
    private let linking: LinkStravaBike
    private let now: () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    /// A sync that stopped with `.paused` and hasn't carried on yet.
    private var pause: SyncPause?
    /// The `failure` the store calls before a sync decision set (the purge, reconciliation and
    /// cache read), which the next successful read clears.
    private var readFailure: SyncError?
    /// The rides the current run has reported saved, shown again when it carries on after a wait.
    private var ridesSaved = 0
    /// Whether the app is in the foreground, where alone a rate-limit wait runs (ADR-0025). The
    /// model is built while the app launches in the foreground.
    private var inForeground = true
    /// The sync running now, so leaving the foreground can cancel its wait and a disconnect can
    /// stop it.
    private var running: Task<Void, Never>?
    private var queue = Queue()
    /// Runs the waiting work, one piece at a time; `nil` when there is none.
    private var worker: Task<Void, Never>?

    typealias DisconnectResult = Result<DisconnectOutcome, DisconnectError>

    public init(
        connection: any SourceConnection,
        bikes: any BikeSource,
        rides: any RideSource,
        cache: any StravaCache,
        bikeRepository: any BikeRepository,
        now: @escaping () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
    ) {
        self.connection = connection
        self.cache = cache
        reconciliation = ReconcileBikes(repository: bikeRepository)
        sync = SyncStrava(bikes: bikes, rides: rides, cache: cache, bikeRepository: bikeRepository)
        disconnection = DisconnectStrava(connection: connection, cache: cache, bikeRepository: bikeRepository)
        linking = LinkStravaBike(repository: bikeRepository, cache: cache)
        self.now = now
        self.sleep = sleep
    }

    /// At launch and whenever the app becomes active: purges, reconciles bikes (ADR-0009), then
    /// syncs when one is due.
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
    /// the syncs, connects and links waiting, and runs next. A connect or link already running
    /// finishes first.
    /// A disconnect asked for while one waits or runs joins it.
    func disconnect() async -> DisconnectResult {
        await withCheckedContinuation { waiter in
            queue.addDisconnect(waiter)
            // Nothing to cancel or start when it joined a running disconnect.
            running?.cancel()
            startWorker()
        }
    }

    /// Connects this device with the sign-in's callback (ADR-0025), after the work before it,
    /// and on success asks for a sync without waiting for it. Dropped while a disconnect waits or
    /// runs: its token deletion would undo the connect, or the connect its disconnect. A running
    /// sync finishes first, a rate-limit wait too, so the sheet is offered only when not `.connected`.
    func connect(callback: URL, request: AuthorizationRequest) async -> ConnectOutcome {
        guard !queue.isDisconnecting else {
            return .dropped
        }
        return await withCheckedContinuation { waiter in
            queue.add(PendingConnect(callback: callback, request: request, waiter: waiter))
            startWorker()
        }
    }

    /// Links a cached Strava bike to a new or an unlinked bike (ADR-0030), after the work before
    /// it, and returns how it ended. A running sync finishes first, so the link list it checks is
    /// the sync's. That includes its rate-limit wait, up to 15 minutes until the app leaves the
    /// foreground, so a screen asking for a link shouldn't hold the user until it returns.
    /// Dropped while a disconnect waits or runs: the disconnect deletes the cache the link list
    /// comes from, and unlinks every bike.
    func link(_ stravaBike: StravaBike, as target: LinkTarget) async -> LinkRequestOutcome {
        guard !queue.isDisconnecting else {
            return .dropped
        }
        return await withCheckedContinuation { waiter in
            queue.add(PendingLink(stravaBike: stravaBike, target: target, waiter: waiter))
            startWorker()
        }
    }

    /// Returns when the run this request joined has ended, at once when it is dropped.
    private func request(_ trigger: SyncTrigger) async {
        // A sync asked for while a disconnect waits or runs is dropped: it would run without
        // tokens or refill the cache being deleted (ADR-0025).
        guard !queue.isDisconnecting else {
            return
        }
        await withCheckedContinuation { waiter in
            queue.addSync(trigger, waiter: waiter)
            startWorker()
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

    /// Runs the waiting work, in the queue's order, until none is left.
    private func work() async {
        while let next = queue.next() {
            switch next {
            case .disconnect:
                let result = await runDisconnect()
                queue.endDisconnect().forEach { $0.resume(returning: result) }
            case let .connect(pending):
                await pending.waiter.resume(returning: runConnect(callback: pending.callback, request: pending.request))
            case let .link(pending):
                await pending.waiter.resume(returning: runLink(pending.stravaBike, as: pending.target))
            case let .sync(trigger, waiters):
                // A task of its own, so leaving the foreground or a disconnect cancels the sync
                // and nothing else.
                let task = Task { await perform(trigger) }
                running = task
                await task.value
                running = nil
                waiters.forEach { $0.resume() }
            }
        }
        worker = nil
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
        if !queue.isDisconnecting {
            queue.addSync(.syncNow, waiter: nil)
        }
        return .connected
    }

    /// Runs `LinkStravaBike`. A failure is the caller's to show, not the sync's `failure`.
    private func runLink(_ stravaBike: StravaBike, as target: LinkTarget) async -> LinkRequestOutcome {
        let outcome: LinkOutcome
        do throws(RepositoryError) {
            outcome = try await linking.run(stravaBike, as: target, now: now())
        } catch {
            return .failed(error)
        }
        switch outcome {
        case .linked:
            savedChanges += 1
            return .linked
        case .gone: return .gone
        case .alreadyLinked: return .alreadyLinked
        case .notOffered: return .notOffered
        }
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
        case .failure(.source), .failure(.unlink):
            // Unlinking the bikes or deleting the tokens failed, after the cache was deleted, so a
            // pause has no saved progress left. (A cancelled revoke, which deletes nothing, can't
            // happen here: nothing cancels the worker.)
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
                // Whether or not a sync is due or possible (ADR-0025). A sync reconciles again.
                // A merge deleted bikes, so screens showing bikes reload.
                if try await reconciliation.run() {
                    savedChanges += 1
                }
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
