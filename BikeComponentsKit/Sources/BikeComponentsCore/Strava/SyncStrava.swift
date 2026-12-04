import Foundation

/// Why a Strava sync stopped without finishing or pausing (ADR-0025).
package enum SyncError: Error, Sendable, Equatable {
    /// A Strava port failed in a way a resume wouldn't fix, or its call was cancelled.
    case source(SourceError)
    case repository(RepositoryError)
    /// The sync's task was cancelled between pages. The saved pages are kept.
    case cancelled
}

/// How a Strava sync that didn't throw ended (ADR-0025).
package enum SyncOutcome: Sendable, Equatable {
    /// Every bike and ride was saved. `startedAt` is recorded as the last completed sync.
    case completed(startedAt: Date)
    /// Stopped with its progress saved; the next run resumes it.
    case paused(SourceError)
}

/// Refreshes the Strava cache in full: bikes, then every page of rides, resuming an
/// interrupted sync (ADR-0024, ADR-0025). It first reconciles the app's bikes (ADR-0009), and
/// writes nothing else to the store.
package struct SyncStrava: Sendable {
    /// ADR-0025: 200 activities a page, the widely reported maximum.
    private static let pageSize = 200

    private let bikes: any BikeSource
    private let rides: any RideSource
    private let cache: any StravaCache
    private let reconciliation: ReconcileBikes

    package init(
        bikes: any BikeSource,
        rides: any RideSource,
        cache: any StravaCache,
        bikeRepository: any BikeRepository,
    ) {
        self.bikes = bikes
        self.rides = rides
        self.cache = cache
        reconciliation = ReconcileBikes(repository: bikeRepository)
    }

    /// Runs the sync. `progress` is called after each saved page with the number of distinct
    /// rides this sync has saved so far, a resumed sync's earlier runs included; Strava gives no total.
    ///
    /// Refused tokens delete the cache before `.source(.authorizationRejected)` is thrown (ADR-0024).
    package func run(now: Date, progress: @Sendable (Int) async -> Void) async throws(SyncError) -> SyncOutcome {
        do throws(SyncError) {
            return try await sync(now: now, progress: progress)
        } catch .source(.authorizationRejected) {
            try await repository { () async throws(RepositoryError) in try await cache.deleteAll() }
            throw .source(.authorizationRejected)
        } catch let .source(error) where Self.pauses(on: error) {
            return .paused(error)
        }
    }

    /// Whether `error` pauses the sync, its progress saved for the next run to resume (ADR-0025).
    /// The rest need the user (`notConnected`, `authorizationRejected`), would fail again
    /// (`unreadableResponse`), or were asked for (`cancelled`), and are thrown. `invalidCallback`
    /// and `missingScopes` come only from connecting.
    private static func pauses(on error: SourceError) -> Bool {
        switch error {
        case .rateLimited, .offline, .unavailable:
            true
        case .notConnected, .authorizationRejected, .unreadableResponse, .cancelled, .invalidCallback, .missingScopes:
            false
        }
    }

    private func sync(now: Date, progress: @Sendable (Int) async -> Void) async throws(SyncError) -> SyncOutcome {
        try await repository { () async throws(RepositoryError) in
            try await cache.purge(olderThan: SyncPolicy.purgeCutoff(now: now))
        }
        _ = try await repository { () async throws(RepositoryError) in try await reconciliation.run() }
        let snapshot = try await repository { () async throws(RepositoryError) in try await cache.load() }

        let startedAt: Date
        var before: Date?
        var savedRideIDs = Set<String>()
        if let inProgress = snapshot.state.inProgress, SyncPolicy.canResume(inProgress, now: now) {
            startedAt = inProgress.startedAt
            before = inProgress.resumeBefore
            savedRideIDs = Set(snapshot.rides.filter { $0.value.seenBy == startedAt }.keys)
        } else {
            startedAt = now
            let bikes = try await source { () async throws(SourceError) in try await self.bikes.bikes() }
            try await repository { () async throws(RepositoryError) in
                try await cache.saveBikes(bikes, seenBy: startedAt)
            }
        }

        while true {
            let activities = try await source { () async throws(SourceError) in
                try await rides.activities(before: before, pageSize: Self.pageSize)
            }
            let page = try source { () throws(SourceError) in try ActivityPage(activities: activities, before: before) }
            guard let nextBefore = page.nextBefore else { break }

            // The page that ends the sync is saved too: it repeats the previous page's last
            // second, which may hold rides the previous page was cut off before.
            try await repository { () async throws(RepositoryError) in
                try await cache.saveRides(page.rides, seenBy: startedAt, resumeBefore: nextBefore)
            }
            savedRideIDs.formUnion(page.rides.map(\.id))
            await progress(savedRideIDs.count)
            if page.endsSync {
                break
            }
            before = nextBefore
            if Task.isCancelled {
                throw .cancelled
            }
        }

        try await repository { () async throws(RepositoryError) in try await cache.completeSync(startedAt: startedAt) }
        return .completed(startedAt: startedAt)
    }

    private func source<T>(_ body: () async throws(SourceError) -> T) async throws(SyncError) -> T {
        do { return try await body() } catch { throw .source(error) }
    }

    private func source<T>(_ body: () throws(SourceError) -> T) throws(SyncError) -> T {
        do { return try body() } catch { throw .source(error) }
    }

    private func repository<T>(_ body: () async throws(RepositoryError) -> T) async throws(SyncError) -> T {
        do { return try await body() } catch { throw .repository(error) }
    }
}
