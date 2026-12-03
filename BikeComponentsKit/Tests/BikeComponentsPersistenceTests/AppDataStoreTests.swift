import BikeComponentsCore
@testable import BikeComponentsPersistence
import Foundation
import Testing

extension AppDataStore {
    /// Whether the store's own code runs on the main thread (ADR-0007's check).
    func isOnMainThread() -> Bool {
        Thread.isMainThread
    }
}

/// The SwiftData store's own rules; `BikeRepositoryTests` holds the ones the fake shares.
struct `App data store` {
    /// ADR-0007: `@ModelActor` ran on the main thread when called from the main actor. The
    /// plain actor must not, and Core Data's concurrency assertions (on in `just test`) must
    /// stay quiet for a store built on the main actor and used from it.
    @MainActor
    @Test func `the store runs off the main thread when called from the main actor`() async throws {
        let store = try inMemoryStore(with: [
            Bike(id: UUID(), gearID: "b1", name: "Gravel Machine"),
            Bike(id: UUID(), gearID: "b1", name: nil),
        ])

        let bikes = try await store.bikes()
        try await store.merge(BikeMerge.merges(in: bikes))
        let onMainThread = await store.isOnMainThread()

        #expect(onMainThread == false)
        #expect(try await store.bikes().count == 1)
    }

    @Test func `a record without a UUID is unreadable`() async throws {
        let store = try inMemoryStore(withRecords: [BikeRecord(uuid: nil, gearID: "b1", name: nil)])

        await #expect(throws: RepositoryError.unreadableRecord(detail: "BikeRecord without a uuid")) {
            try await store.bikes()
        }
    }

    /// The gear ID check maps the record holding the gear ID, so one without a UUID fails loudly
    /// rather than passing as free or naming no holder (ADR-0007).
    @Test func `inserting a bike whose gear ID a record without a UUID holds is unreadable`() async throws {
        let store = try inMemoryStore(withRecords: [BikeRecord(uuid: nil, gearID: "b1", name: nil)])

        await #expect(throws: RepositoryError.unreadableRecord(detail: "BikeRecord without a uuid")) {
            try await store.insert(Bike(id: UUID(), gearID: "b1", name: nil))
        }
    }

    @Test func `saving a bike whose gear ID a record without a UUID holds is unreadable`() async throws {
        let id = UUID()
        let store = try inMemoryStore(withRecords: [
            BikeRecord(uuid: id, gearID: nil, name: "Old"),
            BikeRecord(uuid: nil, gearID: "b1", name: nil),
        ])

        await #expect(throws: RepositoryError.unreadableRecord(detail: "BikeRecord without a uuid")) {
            try await store.save(Bike(id: id, gearID: "b1", name: "New"))
        }
    }
}
