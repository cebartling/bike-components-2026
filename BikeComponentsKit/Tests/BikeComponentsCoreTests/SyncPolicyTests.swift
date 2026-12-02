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
    pause: SyncPause? = nil,
) -> SyncDecision {
    SyncPolicy.decide(
        trigger: trigger,
        status: status,
        state: SyncState(
            lastCompletedSync: lastCompletedSync,
            inProgress: inProgressStartedAt.map { SyncState.InProgress(startedAt: $0, resumeBefore: nil) },
        ),
        pause: pause,
        now: now,
    )
}

struct `Sync triggers` {
    @Test(arguments: [ConnectionStatus.notConnected, .needsReconnect], [SyncTrigger.becameActive, .syncNow])
    func `a device that isn't connected never syncs`(status: ConnectionStatus, trigger: SyncTrigger) {
        #expect(decision(trigger, status: status, lastCompletedSync: nil) == .skip)
    }

    @Test func `becoming active syncs a device that never synced`() {
        #expect(decision(.becameActive, lastCompletedSync: nil) == .sync)
    }

    @Test func `becoming active syncs when the last sync is over 24 hours old`() {
        #expect(decision(.becameActive, lastCompletedSync: ago(24 * hour + 1)) == .sync)
    }

    @Test func `becoming active does nothing when the last sync is exactly 24 hours old`() {
        #expect(decision(.becameActive, lastCompletedSync: ago(24 * hour)) == .skip)
    }

    @Test func `becoming active does nothing after a recent sync`() {
        #expect(decision(.becameActive, lastCompletedSync: ago(hour)) == .skip)
    }

    @Test func `sync now syncs even after a recent sync`() {
        #expect(decision(.syncNow, lastCompletedSync: ago(60)) == .sync)
    }

    @Test(arguments: [SyncTrigger.becameActive, .syncNow])
    func `an interrupted sync is resumed, even when the last completed one is recent`(trigger: SyncTrigger) {
        // A sync can only be in progress if it started after the last completed one.
        #expect(decision(trigger, lastCompletedSync: ago(2 * hour), inProgressStartedAt: ago(hour)) == .resume)
    }

    @Test func `an interrupted sync that started over 24 hours ago starts again`() {
        #expect(decision(.syncNow, lastCompletedSync: ago(30 * hour), inProgressStartedAt: ago(25 * hour)) == .sync)
    }

    @Test func `sync now shows a known reset that is still ahead, without a request`() {
        let reset = now.addingTimeInterval(3 * hour)
        let paused = SyncPause(resumesAfter: reset)

        #expect(decision(.syncNow, inProgressStartedAt: ago(hour), pause: paused) == .showReset(reset))
    }

    @Test func `becoming active does nothing while a known reset is ahead`() {
        let reset = now.addingTimeInterval(3 * hour)
        let paused = SyncPause(resumesAfter: reset)

        #expect(decision(.becameActive, lastCompletedSync: ago(30 * hour), pause: paused) == .skip)
    }

    /// A wait cancelled by leaving the foreground left a pause whose reset is near: it is waited
    /// out again, whatever the trigger, up to the same 15 minutes as `afterRateLimit`.
    @Test(arguments: [SyncTrigger.becameActive, .syncNow], [60.0, 15 * 60.0])
    func `a known reset within 15 minutes is waited out again`(trigger: SyncTrigger, secondsAhead: TimeInterval) {
        let reset = now.addingTimeInterval(secondsAhead)
        let paused = SyncPause(resumesAfter: reset)

        #expect(decision(trigger, lastCompletedSync: ago(hour), pause: paused) == .wait(until: reset))
    }

    @Test(arguments: [ConnectionStatus.notConnected, .needsReconnect])
    func `a device that isn't connected doesn't wait for a near reset`(status: ConnectionStatus) {
        let paused = SyncPause(resumesAfter: now.addingTimeInterval(60))

        #expect(decision(.syncNow, status: status, pause: paused) == .skip)
    }

    @Test func `a reset that has passed no longer blocks a sync`() {
        let resumed = decision(
            .becameActive,
            lastCompletedSync: ago(2 * hour),
            inProgressStartedAt: ago(hour),
            pause: SyncPause(resumesAfter: now),
        )
        let passed = SyncPause(resumesAfter: ago(60))
        let started = decision(.becameActive, lastCompletedSync: ago(30 * hour), pause: passed)

        #expect(resumed == .resume)
        #expect(started == .sync)
    }

    @Test func `a paused sync that saved nothing starts again once its reset has passed, after a recent sync`() {
        // A Sync now hit the daily limit before its first save, so there is no inProgress.
        let paused = SyncPause(resumesAfter: ago(60))

        #expect(decision(.becameActive, lastCompletedSync: ago(2 * hour), pause: paused) == .sync)
    }

    @Test func `a pause with no reset carries on when the app becomes active`() {
        // Offline or unavailable: nothing to wait for.
        let paused = SyncPause(resumesAfter: nil)

        let started = decision(.becameActive, lastCompletedSync: ago(2 * hour), pause: paused)
        let resumed = decision(
            .becameActive,
            lastCompletedSync: ago(2 * hour),
            inProgressStartedAt: ago(hour),
            pause: paused,
        )

        #expect(started == .sync)
        #expect(resumed == .resume)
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

/// ADR-0024: cached Strava data is shown only while the last completed sync is under 48 hours old.
struct `Showing cached data` {
    @Test(arguments: [
        (nil, false),
        (ago(0), true),
        (ago(48 * hour - 1), true),
        (ago(48 * hour), false),
        (ago(72 * hour), false),
    ] as [(Date?, Bool)])
    func `cached data is shown for 48 hours after the last completed sync`(
        lastCompletedSync: Date?,
        shown: Bool,
    ) {
        #expect(SyncPolicy.showsCachedData(lastCompletedSync: lastCompletedSync, now: now) == shown)
    }
}
