import BikeComponentsCore
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)
private let hour: TimeInterval = 3600

private func ago(_ seconds: TimeInterval) -> Date {
    now.addingTimeInterval(-seconds)
}

private func decision(
    _ trigger: SyncTrigger,
    status: ConnectionStatus = .connected,
    lastCompletedSync: Date? = nil,
    inProgressStartedAt: Date? = nil,
    pausedUntil: Date? = nil,
) -> SyncDecision {
    SyncPolicy.decide(
        trigger: trigger,
        status: status,
        state: SyncState(
            lastCompletedSync: lastCompletedSync,
            inProgress: inProgressStartedAt.map { SyncState.InProgress(startedAt: $0, resumeBefore: nil) },
        ),
        pausedUntil: pausedUntil,
        now: now,
    )
}

struct `Sync triggers` {
    @Test(arguments: [ConnectionStatus.notConnected, .needsReconnect], [SyncTrigger.becameActive, .syncNow])
    func `a device that isn't connected never syncs`(status: ConnectionStatus, trigger: SyncTrigger) {
        #expect(decision(trigger, status: status, lastCompletedSync: nil) == .none)
    }

    @Test func `becoming active syncs a device that never synced`() {
        #expect(decision(.becameActive, lastCompletedSync: nil) == .sync)
    }

    @Test func `becoming active syncs when the last sync is over 24 hours old`() {
        #expect(decision(.becameActive, lastCompletedSync: ago(24 * hour + 1)) == .sync)
    }

    @Test func `becoming active does nothing when the last sync is exactly 24 hours old`() {
        #expect(decision(.becameActive, lastCompletedSync: ago(24 * hour)) == .none)
    }

    @Test func `becoming active does nothing after a recent sync`() {
        #expect(decision(.becameActive, lastCompletedSync: ago(hour)) == .none)
    }

    @Test func `sync now syncs even after a recent sync`() {
        #expect(decision(.syncNow, lastCompletedSync: ago(60)) == .sync)
    }

    @Test(arguments: [SyncTrigger.becameActive, .syncNow])
    func `an interrupted sync is resumed, even after a recent completed one`(trigger: SyncTrigger) {
        #expect(decision(trigger, lastCompletedSync: ago(60), inProgressStartedAt: ago(hour)) == .resume)
    }

    @Test func `an interrupted sync that started over 24 hours ago starts again`() {
        #expect(decision(.syncNow, lastCompletedSync: ago(30 * hour), inProgressStartedAt: ago(25 * hour)) == .sync)
    }

    @Test func `sync now shows a known reset that is still ahead, without a request`() {
        let reset = now.addingTimeInterval(3 * hour)

        #expect(decision(.syncNow, inProgressStartedAt: ago(hour), pausedUntil: reset) == .showReset(reset))
    }

    @Test func `becoming active does nothing while a known reset is ahead`() {
        let reset = now.addingTimeInterval(3 * hour)

        #expect(decision(.becameActive, lastCompletedSync: ago(30 * hour), pausedUntil: reset) == .none)
    }

    @Test func `a reset that has passed no longer blocks a sync`() {
        let resumed = decision(
            .becameActive,
            lastCompletedSync: ago(60),
            inProgressStartedAt: ago(hour),
            pausedUntil: now,
        )
        let started = decision(.becameActive, lastCompletedSync: ago(30 * hour), pausedUntil: ago(60))

        #expect(resumed == .resume)
        #expect(started == .sync)
    }
}

struct `Sync resume window` {
    @Test func `a sync that started under 24 hours ago can be resumed`() {
        let inProgress = SyncState.InProgress(startedAt: ago(24 * hour - 1), resumeBefore: nil)

        #expect(SyncPolicy.canResume(inProgress, now: now))
    }

    @Test func `a sync that started exactly 24 hours ago can't be resumed`() {
        let inProgress = SyncState.InProgress(startedAt: ago(24 * hour), resumeBefore: nil)

        #expect(!SyncPolicy.canResume(inProgress, now: now))
    }
}

struct `Rate limits` {
    @Test(arguments: [0.0, 300.0, 900.0])
    func `a reset within 15 minutes is waited out`(secondsAhead: TimeInterval) {
        let reset = now.addingTimeInterval(secondsAhead)

        #expect(SyncPolicy.afterRateLimit(resetsAt: reset, now: now) == .wait(until: reset))
    }

    @Test func `a reset in the past is waited out at once`() {
        let reset = ago(30)

        #expect(SyncPolicy.afterRateLimit(resetsAt: reset, now: now) == .wait(until: reset))
    }

    @Test func `a reset more than 15 minutes away pauses the sync until then`() {
        let reset = now.addingTimeInterval(15 * 60 + 1)

        #expect(SyncPolicy.afterRateLimit(resetsAt: reset, now: now) == .pause(resumesAfter: reset))
    }
}
