import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The app-wide sync model over the Strava ports and the cache (ADR-0010, ADR-0025).
func makeSyncModel(
    connection: any SourceConnection,
    bikes: any BikeSource,
    rides: any RideSource,
    cache: any StravaCache,
) -> SyncModel {
    SyncModel(
        connection: connection,
        bikes: bikes,
        rides: rides,
        cache: cache,
        now: { Date.now },
        sleep: { try await Task.sleep(for: $0) },
    )
}
