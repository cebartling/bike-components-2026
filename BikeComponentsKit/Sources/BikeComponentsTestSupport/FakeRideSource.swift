import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `RideSource` over a fixed list of activities. It pages them as ADR-0025 says
/// Strava does: the activities that start strictly before `before`, in the stored order (so
/// a test can store them out of order), at most `pageSize`, or the cap when it is smaller.
package final class FakeRideSource: RideSource {
    package struct Request: Sendable, Equatable {
        package let before: Date?
        package let pageSize: Int

        package init(before: Date?, pageSize: Int) {
            self.before = before
            self.pageSize = pageSize
        }
    }

    /// What a call does besides answering.
    package enum Interruption: Sendable {
        /// Throws instead of answering.
        case fail(SourceError)
        /// Cancels the calling task, then answers: a really cancelled task (ADR-0012).
        case cancelCaller
        /// Runs `action`, then answers: lets a test look at its caller in the middle of a sync.
        case run(@Sendable () async -> Void)
    }

    private let stored: [StravaActivity]
    private let pageSizeCap: Int?
    /// Keyed by call number, counted from 1.
    private let interruptions: [Int: Interruption]
    private let recorded = Mutex<[Request]>([])

    /// `pageSizeCap` stands in for a `per_page` maximum below the size asked for.
    package init(activities: [StravaActivity], pageSizeCap: Int?, interruptions: [Int: Interruption]) {
        stored = activities
        self.pageSizeCap = pageSizeCap
        self.interruptions = interruptions
    }

    /// Every request, in order.
    package var requests: [Request] {
        recorded.withLock { $0 }
    }

    package func activities(before: Date?, pageSize: Int) async throws(SourceError) -> [StravaActivity] {
        let call = recorded.withLock {
            $0.append(Request(before: before, pageSize: pageSize))
            return $0.count
        }
        switch interruptions[call] {
        case let .fail(error):
            throw error
        case .cancelCaller:
            withUnsafeCurrentTask { $0?.cancel() }
        case let .run(action):
            await action()
        case nil:
            break
        }
        let page = stored.filter { activity in before.map { activity.start < $0 } ?? true }
        return Array(page.prefix(min(pageSize, pageSizeCap ?? pageSize)))
    }
}
