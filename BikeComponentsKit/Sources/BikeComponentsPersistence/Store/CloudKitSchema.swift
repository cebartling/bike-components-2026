#if DEBUG
    import CoreData
    import Foundation
    import os
    import SwiftData

    /// Creates or updates the CloudKit development schema from the store's current schema
    /// (ADR-0009). Debug builds only: the composition root calls it when a launch argument asks,
    /// after a schema change, before the store opens. Production gets the schema by a deploy in
    /// the CloudKit Console. Core Data is used here only, as ADR-0009 allows: SwiftData has no
    /// call for it.
    @concurrent
    public func initializeCloudKitSchema(at url: URL, cloudKitContainer: String) async throws(AppDataStoreError) {
        let operation = "initialize the CloudKit schema for the store"
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true,
            )
            guard let model = NSManagedObjectModel.makeManagedObjectModel(
                for: Schema(versionedSchema: SchemaV1.self),
            ) else {
                throw CloudKitSchemaFailure.noManagedObjectModel
            }
            let description = NSPersistentStoreDescription(url: url)
            description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
                containerIdentifier: cloudKitContainer,
            )
            description.shouldAddStoreAsynchronously = false
            let container = NSPersistentCloudKitContainer(name: "BikeComponents", managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            try await loadStores(of: container)
            try container.initializeCloudKitSchema()
            // Closes the store, so SwiftData can open it next.
            for store in container.persistentStoreCoordinator.persistentStores {
                try container.persistentStoreCoordinator.remove(store)
            }
        } catch {
            throw .failure(operation, url, error)
        }
        Logger.persistence.notice("""
        CloudKit schema initialized: schema \(String(describing: SchemaV1.versionIdentifier), privacy: .public)
        """)
    }

    private enum CloudKitSchemaFailure: Error {
        case noManagedObjectModel
    }

    /// `loadPersistentStores` only takes a callback (ADR-0005: wrapped in a checked continuation).
    /// It calls it once per store description, and there is one.
    private func loadStores(of container: NSPersistentCloudKitContainer) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            container.loadPersistentStores { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
#endif
