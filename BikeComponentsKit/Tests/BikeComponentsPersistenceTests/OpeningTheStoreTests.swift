import BikeComponentsCore
@testable import BikeComponentsPersistence
import Foundation
import SwiftData
import Testing

/// Opening the store on disk (ADR-0007), without CloudKit: tests keep `.none` (ADR-0009).
struct `Opening the store` {
    @Test func `a new store is created with its directory and opens empty`() async throws {
        try await withTemporaryDirectory { directory in
            let url = directory.appending(path: "Application Support/BikeComponents.store")

            let store = try openStore(at: url, cloudKitDatabase: .none)

            #expect(try await store.bikes().isEmpty)
            #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }

    @Test func `a store that can't be opened fails with its path and cause, and is left as it was`() async throws {
        try await withTemporaryDirectory { directory in
            let url = directory.appending(path: "BikeComponents.store")
            let damaged = Data("not a store".utf8)
            try damaged.write(to: url)

            let error = try #require(throws: AppDataStoreError.self) {
                try openStore(at: url, cloudKitDatabase: .none)
            }

            #expect(error.path == url.path(percentEncoded: false))
            #expect(!error.cause.isEmpty)
            #expect(String(describing: error).hasPrefix("Couldn't open the store at \(error.path): "))
            #expect(try Data(contentsOf: url) == damaged)
        }
    }
}
