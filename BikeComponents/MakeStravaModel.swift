import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The Strava screen's model factory, with the connect sheet's inside it (ADR-0010, ADR-0025).
func makeStravaModelFactory(
    connection: any SourceConnection,
    cache: any StravaCache,
    syncModel: SyncModel,
) -> () -> StravaModel {
    {
        StravaModel(
            connection: connection,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
            makeConnectModel: { ConnectStravaModel(connection: connection, syncModel: syncModel) },
        )
    }
}
