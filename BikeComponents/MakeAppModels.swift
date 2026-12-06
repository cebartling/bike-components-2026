import BikeComponentsPersistence
import BikeComponentsStrava
import BikeComponentsUI
import Foundation

/// The CloudKit container the store syncs through (ADR-0009), as the entitlements name it.
private let cloudKitContainer = "iCloud.com.pintailconsultingllc.BikeComponents"

/// The launch's `start` (ADR-0010): opens the store, builds the adapters once and returns the
/// app-wide models. A store that can't be opened fails the launch with `AppDataStoreError`
/// (ADR-0007), and a missing or bad `TokenBrokerHost` with `StravaConfigurationError` (ADR-0013).
func makeAppModels() async throws -> AppModels {
    let storeURL = URL.applicationSupportDirectory.appending(path: "BikeComponents.store")
    #if DEBUG
        // ADR-0009: initialize the CloudKit development schema by hand, after a schema change,
        // when the launch argument asks.
        if ProcessInfo.processInfo.arguments.contains("-InitializeCloudKitSchema") {
            try await initializeCloudKitSchema(at: storeURL, cloudKitContainer: cloudKitContainer)
        }
    #endif
    let bikeRepository = try await openAppDataStore(at: storeURL, cloudKitContainer: cloudKitContainer)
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
        bikeRepository: bikeRepository,
    )
    return AppModels(
        syncModel: syncModel,
        makeRootModel: makeRootModelFactory(
            bikeRepository: bikeRepository,
            cache: cache,
            syncModel: syncModel,
            makeBikeModel: makeBikeModelFactory(bikeRepository: bikeRepository, cache: cache, syncModel: syncModel),
            makeStravaModel: makeStravaModelFactory(connection: strava.connection, cache: cache, syncModel: syncModel),
        ),
    )
}
