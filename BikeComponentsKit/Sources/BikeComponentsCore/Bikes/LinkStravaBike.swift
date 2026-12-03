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
}

/// Links a cached Strava bike to a bike by its gear ID (ADR-0024, ADR-0030). It runs under
/// `SyncModel`'s one-at-a-time guard (ADR-0025).
///
/// A `gearIDTaken` is thrown at once: another bike holds the gear ID, and reconciliation
/// (ADR-0009) would keep it there, so a retry couldn't succeed.
package struct LinkStravaBike: Sendable {
    private let repository: any BikeRepository

    package init(repository: any BikeRepository) {
        self.repository = repository
    }

    package func run(_ stravaBike: StravaBike, as target: LinkTarget) async throws(RepositoryError) -> LinkOutcome {
        switch target {
        case let .newBike(name):
            try await repository.insert(Bike(id: UUID(), gearID: stravaBike.gearID, name: name))
            return .linked
        case let .existingBike(id):
            // The stored name, not a caller's copy: a link never changes a bike's name (ADR-0026).
            guard let stored = try await repository.bikes().first(where: { $0.id == id }) else { return .gone }
            let linked = Bike(id: id, gearID: stravaBike.gearID, name: stored.name)
            switch try await repository.save(linked) {
            case .saved: return .linked
            case .gone: return .gone
            }
        }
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
