import BikeComponentsCore
import BikeComponentsStrava
import BikeComponentsUI
import Foundation

/// The app-wide sync model over the Strava adapter's ports and the cache (ADR-0010, ADR-0025).
func makeSyncModel(strava: StravaAdapter, cache: any StravaCache) -> SyncModel {
    SyncModel(
        connection: strava.connection,
        bikes: strava.bikes,
        rides: strava.rides,
        cache: cache,
        now: { Date.now },
        sleep: { try await Task.sleep(for: $0) },
    )
}
