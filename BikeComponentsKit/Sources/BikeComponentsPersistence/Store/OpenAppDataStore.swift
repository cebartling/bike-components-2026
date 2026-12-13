import BikeComponentsCore
import Foundation
import os
import SwiftData

/// Why the store couldn't be opened or migrated (ADR-0007, ADR-0011). The launch fails with it
/// and shows its description, which names the store's path and the cause.
public struct AppDataStoreError: Error, Equatable, CustomStringConvertible {
    /// What was being done, as the description says it ("open the store").
    let operation: String
    public let path: String
    /// The framework error's type and description.
    public let cause: String

    public var description: String {
        "Couldn't \(operation) at \(path): \(cause)"
    }

    /// Logs the failure once, where the adapter throws it (ADR-0016), and returns it.
    static func failure(_ operation: String, _ url: URL, _ error: any Error) -> AppDataStoreError {
        let type = String(describing: type(of: error))
        let nsError = error as NSError
        Logger.persistence.error("""
        Couldn't \(operation, privacy: .public) \(url.lastPathComponent, privacy: .public): \
        \(type, privacy: .public) \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) \
        \(error.localizedDescription, privacy: .private)
        """)
        return AppDataStoreError(
            operation: operation,
            path: url.path(percentEncoded: false),
            cause: "\(type) \(error.localizedDescription)",
        )
    }
}

/// Opens the app's store at `url`, creating it and its directory when missing, migrating it if
/// needed, and syncing it to the user's private CloudKit database in `cloudKitContainer`
/// (ADR-0009). Runs off the caller's actor (ADR-0007). A store it can't open is never deleted,
/// recreated or replaced: the error says why, and the launch fails. The adapter it returns is
/// both repository ports, over one actor and one context (ADR-0007, ADR-0034).
@concurrent
public func openAppDataStore(
    at url: URL,
    cloudKitContainer: String,
) async throws(AppDataStoreError) -> any BikeRepository & ComponentRepository {
    try openStore(at: url, cloudKitDatabase: .private(cloudKitContainer))
}

/// `openAppDataStore(at:cloudKitContainer:)` with any CloudKit database: tests pass `.none`.
func openStore(
    at url: URL,
    cloudKitDatabase: ModelConfiguration.CloudKitDatabase,
) throws(AppDataStoreError) -> AppDataStore {
    let started = ContinuousClock.now
    let container: ModelContainer
    do {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )
        container = try AppDataSchema.container(ModelConfiguration(url: url, cloudKitDatabase: cloudKitDatabase))
    } catch {
        throw .failure("open the store", url, error)
    }
    Logger.persistence.notice("""
    Store opened: \(url.lastPathComponent, privacy: .public), schema \
    \(String(describing: SchemaV1.versionIdentifier), privacy: .public) in \
    \(String(describing: ContinuousClock.now - started), privacy: .public)
    """)
    return AppDataStore(container: container)
}
