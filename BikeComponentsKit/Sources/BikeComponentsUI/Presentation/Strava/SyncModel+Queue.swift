import BikeComponentsCore
import Foundation

extension SyncModel {
    /// A piece of work the queue hands the model to run.
    enum Work {
        case disconnect
        case connect(PendingConnect)
        case link(PendingLink)
        case sync(SyncTrigger, waiters: [CheckedContinuation<Void, Never>])
    }

    /// A connect waiting for the work before it.
    struct PendingConnect {
        let callback: URL
        let request: AuthorizationRequest
        let waiter: CheckedContinuation<ConnectOutcome, Never>
    }

    /// A bike link waiting for the work before it.
    struct PendingLink {
        let stravaBike: StravaBike
        let target: LinkTarget
        let waiter: CheckedContinuation<LinkRequestOutcome, Never>
    }

    /// The work waiting to run (ADR-0025): which runs next, which requests combine, and what a
    /// disconnect drops. `SyncModel` runs what `next()` hands it, one piece at a time.
    struct Queue {
        /// Sync requests waiting for the work before them, combined into one run.
        private var sync: (trigger: SyncTrigger, waiters: [CheckedContinuation<Void, Never>])?
        /// Disconnect requests waiting to run, and then those that joined the one running.
        private var pendingDisconnect: [CheckedContinuation<DisconnectResult, Never>]?
        private var disconnecting: [CheckedContinuation<DisconnectResult, Never>]?
        /// Connects waiting to run, in the order asked. Each callback is its own, so they never combine.
        private var connects: [PendingConnect] = []
        /// Links waiting to run, in the order asked. Each links its own bike, so they never combine.
        private var links: [PendingLink] = []

        /// Whether a disconnect waits or runs: syncs, connects and links asked for now are dropped.
        var isDisconnecting: Bool {
            pendingDisconnect != nil || disconnecting != nil
        }

        /// Adds a sync to the one waiting, or makes it the one waiting. `waiter` is `nil` when no
        /// caller waits for the run.
        mutating func addSync(_ trigger: SyncTrigger, waiter: CheckedContinuation<Void, Never>?) {
            let waiters = waiter.map { [$0] } ?? []
            if var pending = sync {
                // A sync asked for outranks a check on becoming active.
                if trigger == .syncNow {
                    pending.trigger = .syncNow
                }
                pending.waiters += waiters
                sync = pending
            } else {
                sync = (trigger, waiters)
            }
        }

        mutating func add(_ connect: PendingConnect) {
            connects.append(connect)
        }

        mutating func add(_ link: PendingLink) {
            links.append(link)
        }

        /// Joins the disconnect waiting or running, or waits to run next and drops the syncs,
        /// connects and links waiting.
        mutating func addDisconnect(_ waiter: CheckedContinuation<DisconnectResult, Never>) {
            if disconnecting != nil {
                disconnecting?.append(waiter)
                return
            }
            pendingDisconnect = (pendingDisconnect ?? []) + [waiter]
            sync?.waiters.forEach { $0.resume() }
            sync = nil
            connects.forEach { $0.waiter.resume(returning: .dropped) }
            connects = []
            links.forEach { $0.waiter.resume(returning: .dropped) }
            links = []
        }

        /// Takes the next piece of work: a disconnect before a connect before a link before a
        /// sync. A disconnect runs until `endDisconnect()`.
        mutating func next() -> Work? {
            if let waiters = pendingDisconnect {
                pendingDisconnect = nil
                disconnecting = waiters
                return .disconnect
            }
            if !connects.isEmpty {
                return .connect(connects.removeFirst())
            }
            if !links.isEmpty {
                return .link(links.removeFirst())
            }
            if let sync {
                self.sync = nil
                return .sync(sync.trigger, waiters: sync.waiters)
            }
            return nil
        }

        /// Ends the running disconnect, and returns its waiters and those that joined it.
        mutating func endDisconnect() -> [CheckedContinuation<DisconnectResult, Never>] {
            defer { disconnecting = nil }
            return disconnecting ?? []
        }
    }
}
