import BikeComponentsPersistence
import BikeComponentsStrava
import BikeComponentsUI
import Foundation

/// The launch's `start` (ADR-0010): builds the adapters once and returns the app-wide models.
/// A missing or bad `TokenBrokerHost` fails the launch with `StravaConfigurationError` (ADR-0013).
func makeAppModels() async throws -> AppModels {
    let brokerHost = Bundle.main.object(forInfoDictionaryKey: "TokenBrokerHost") as? String ?? ""
    let session = URLSessionConfiguration.ephemeral
    session.timeoutIntervalForRequest = 30
    let strava = try StravaAdapter(
        configuration: StravaConfiguration(brokerHost: brokerHost),
        transport: URLSessionTransport(session: URLSession(configuration: session)),
        now: { Date.now },
        sleep: { try await Task.sleep(for: $0) },
    )
    // Caches: left out of device backups, as ADR-0024 wants for Strava data.
    let cache = StravaCacheFile(url: URL.cachesDirectory.appending(path: "StravaCache.json"))
    let syncModel = makeSyncModel(
        connection: strava.connection,
        bikes: strava.bikes,
        rides: strava.rides,
        cache: cache,
    )
    return AppModels(
        syncModel: syncModel,
        makeStravaModel: makeStravaModelFactory(connection: strava.connection, cache: cache, syncModel: syncModel),
    )
}
