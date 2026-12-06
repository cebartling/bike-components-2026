import Foundation

/// The bike a Strava bike is linked to.
package enum LinkTarget: Sendable, Equatable {
    /// A new bike with the name the user typed, if any; never Strava's name (ADR-0026).
    case newBike(name: String?)
    /// An existing unlinked bike.
    case existingBike(UUID)
}

/// What a link did. A bike that is gone isn't a failure (ADR-0031).
package enum LinkOutcome: Sendable, Equatable {
    case linked
    /// The existing bike was deleted or merged away, so nothing was saved.
    case gone
    /// The existing bike was linked since the link was asked for (by an earlier link queued
    /// behind a sync, or on another device), so nothing was saved: a link never replaces one.
    case alreadyLinked
    /// The link list no longer offers the Strava bike, so nothing was saved: another bike holds
    /// its gear ID, or cached data isn't shown (a disconnect deleted the cache, or the last
    /// completed sync is over 48 hours old).
    case notOffered
}

/// Links a cached Strava bike to a bike by its gear ID (ADR-0024, ADR-0030). It runs under
/// `SyncModel`'s one-at-a-time guard (ADR-0025), so it may run after the screen that asked for
/// it is out of date: it links only a Strava bike the link list still offers.
///
/// A `gearIDTaken` is thrown at once: another bike holds the gear ID, and reconciliation
/// (ADR-0009) would keep it there, so a retry couldn't succeed.
package struct LinkStravaBike: Sendable {
    private let repository: any BikeRepository
    private let cache: any StravaCache

    package init(repository: any BikeRepository, cache: any StravaCache) {
        self.repository = repository
        self.cache = cache
    }

    package func run(
        _ stravaBike: StravaBike,
        as target: LinkTarget,
        now: Date,
    ) async throws(RepositoryError) -> LinkOutcome {
        let snapshot = try await cache.load()
        let bikes = try await repository.bikes()
        switch target {
        case let .newBike(name):
            guard Self.offers(stravaBike, in: snapshot, besides: bikes, now: now) else { return .notOffered }
            try await repository.insert(Bike(id: UUID(), gearID: stravaBike.gearID, name: name))
            return .linked
        case let .existingBike(id):
            // The stored name, not a caller's copy: a link never changes a bike's name (ADR-0026).
            // A rename saved between `bikes()` and `save(_:)` (another device's, through CloudKit)
            // is still overwritten: a narrow window two store calls can't close.
            guard let stored = bikes.first(where: { $0.id == id }) else { return .gone }
            guard stored.gearID == nil else { return .alreadyLinked }
            guard Self.offers(stravaBike, in: snapshot, besides: bikes, now: now) else { return .notOffered }
            let linked = Bike(id: id, gearID: stravaBike.gearID, name: stored.name)
            switch try await repository.save(linked) {
            case .saved: return .linked
            case .gone: return .gone
            }
        }
    }

    private static func offers(
        _ stravaBike: StravaBike,
        in snapshot: StravaSnapshot,
        besides bikes: [Bike],
        now: Date,
    ) -> Bool {
        snapshot.bikesToLink(besides: bikes, now: now).contains { $0.gearID == stravaBike.gearID }
    }
}

package extension StravaSnapshot {
    /// The cached Strava bikes a link offers: those whose gear ID no bike holds, and none while
    /// cached data isn't shown (ADR-0024, ADR-0030). Unordered.
    func bikesToLink(besides bikes: [Bike], now: Date) -> [StravaBike] {
        guard SyncPolicy.showsCachedData(lastCompletedSync: state.lastCompletedSync, now: now) else { return [] }
        let linked = Set(bikes.compactMap(\.gearID))
        return self.bikes.values.map(\.value).filter { !linked.contains($0.gearID) }
    }
}
