import Foundation

/// Why a bike shows none of Strava's details: no Strava name, odometer, brand, model or frame
/// type (ADR-0026, ADR-0029, ADR-0030). Views word each case.
package enum MissingStravaDetails: Sendable, Equatable {
    /// The bike has no gear ID.
    case unlinked
    /// No cached data is shown: no sync has completed in the last 48 hours (ADR-0024).
    case notSynced
    /// Cached data is shown, but the bike's gear ID isn't among the cached bikes (ADR-0030).
    case notInBikeList
}

/// A bike's Strava details: the cached Strava bike, or why there is none.
package enum StravaDetails: Sendable, Equatable {
    /// Strava's name, odometer (`distance`), brand, model and frame type for the bike.
    case cached(StravaBike)
    case missing(MissingStravaDetails)
}

/// The name a bike is shown with (ADR-0026).
package enum BikeName: Sendable, Equatable {
    /// The bike's own name, else Strava's cached name.
    case named(String)
    /// Neither, and why Strava's name isn't shown.
    case unnamed(MissingStravaDetails)
}

/// What screens show of a bike, so no model repeats the lookup (ADR-0026, ADR-0029, ADR-0030).
package struct BikeDetails: Sendable, Equatable {
    package let name: BikeName
    package let strava: StravaDetails

    /// Looks the bike up in `snapshot`, whose cached data is shown under
    /// `SyncPolicy.showsCachedData` at `now`.
    package init(_ bike: Bike, snapshot: StravaSnapshot, now: Date) {
        strava = Self.strava(of: bike, in: snapshot, now: now)
        name = switch (bike.name, strava) {
        case let (name?, _): .named(name)
        case let (nil, .cached(stravaBike)): .named(stravaBike.name)
        case let (nil, .missing(why)): .unnamed(why)
        }
    }

    private static func strava(of bike: Bike, in snapshot: StravaSnapshot, now: Date) -> StravaDetails {
        guard let gearID = bike.gearID else { return .missing(.unlinked) }
        guard SyncPolicy.showsCachedData(lastCompletedSync: snapshot.state.lastCompletedSync, now: now) else {
            return .missing(.notSynced)
        }
        guard let cached = snapshot.bikes[gearID] else { return .missing(.notInBikeList) }
        return .cached(cached.value)
    }
}
