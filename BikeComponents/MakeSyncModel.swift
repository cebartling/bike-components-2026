import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The app-wide sync model over the Strava ports, the cache and the app's bikes (ADR-0010, ADR-0025).
func makeSyncModel(
    connection: any SourceConnection,
    bikes: any BikeSource,
    rides: any RideSource,
    cache: any StravaCache,
    bikeRepository: any BikeRepository,
) -> SyncModel {
    SyncModel(
        connection: connection,
        bikes: bikes,
        rides: rides,
        cache: cache,
        bikeRepository: bikeRepository,
        now: { Date.now },
        sleep: { try await Task.sleep(for: $0) },
    )
}
