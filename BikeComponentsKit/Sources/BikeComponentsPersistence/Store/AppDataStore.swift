import BikeComponentsCore
import Foundation
import os
import SwiftData

/// The app's SwiftData store behind every repository port (ADR-0007).
///
/// A plain actor, not `@ModelActor`, which ran on the main thread when called from the main
/// actor: its methods run on the actor's own executor, off the caller's. It creates its one
/// context in its initializer, without autosave, and keeps the container so the store stays
/// open. Every write saves once before it returns; a failed save rolls the context back, so
/// the next call starts from the store as it was.
actor AppDataStore: BikeRepository {
    private let container: ModelContainer
    private let context: ModelContext

    init(container: ModelContainer) {
        self.container = container
        let context = ModelContext(container)
        context.autosaveEnabled = false
        self.context = context
    }

    func bikes() throws(RepositoryError) -> [Bike] {
        try fetchBikes().map { record throws(RepositoryError) in try Self.bike(from: record) }
    }

    func merge(_ merges: [BikeMerge]) throws(RepositoryError) {
        let started = ContinuousClock.now
        let records = try fetchBikes()
        var byID: [UUID: BikeRecord] = [:]
        var stored: [UUID: Bike] = [:]
        for record in records {
            let bike = try Self.bike(from: record)
            if byID[bike.id] == nil {
                byID[bike.id] = record
                stored[bike.id] = bike
            }
        }
        var deleted = 0
        for merge in merges {
            // Another device's changes can arrive after `bikes()`: a merge whose winner is gone
            // waits for the next reconciliation, and a loser that is gone is ignored.
            guard let winner = byID[merge.winner] else { continue }
            winner.name = merge.keptName(in: stored)
            for loser in merge.losers.compactMap({ byID[$0] }) {
                context.delete(loser)
                deleted += 1
            }
        }
        try save("merge")
        Logger.persistence.notice("""
        Bikes merged: \(merges.count, privacy: .public) merges, \(deleted, privacy: .public) duplicates deleted \
        in \(String(describing: ContinuousClock.now - started), privacy: .public)
        """)
    }

    /// Touches only linked records: an assignment marks a record changed even when the value is
    /// the same, and every changed record is exported to CloudKit again.
    func unlinkAll() throws(RepositoryError) {
        let linked = try fetchBikes().filter { $0.gearID != nil }
        guard !linked.isEmpty else { return }
        for record in linked {
            record.gearID = nil
        }
        try save("unlinkAll")
        Logger.persistence.notice("Bikes unlinked: \(linked.count, privacy: .public) bikes")
    }

    private func fetchBikes() throws(RepositoryError) -> [BikeRecord] {
        do {
            return try context.fetch(FetchDescriptor<BikeRecord>())
        } catch {
            throw Self.failure("Store fetch", error)
        }
    }

    private func save(_ method: String) throws(RepositoryError) {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw Self.failure("Store save (\(method))", error)
        }
    }

    /// A record that can't make a `Bike` throws: CloudKit's records keep every attribute
    /// optional, so the domain `UUID` can be missing (ADR-0007).
    private static func bike(from record: BikeRecord) throws(RepositoryError) -> Bike {
        guard let uuid = record.uuid else {
            Logger.persistence.error("BikeRecord: unreadableRecord, no uuid")
            throw .unreadableRecord(detail: "BikeRecord without a uuid")
        }
        return Bike(id: uuid, gearID: record.gearID, name: record.name)
    }

    /// Logs the failure once, where it is mapped to `storeFailed`, and returns it (ADR-0011,
    /// ADR-0016): the error's type, and its description as private.
    private static func failure(_ operation: String, _ error: any Error) -> RepositoryError {
        let type = String(describing: type(of: error))
        Logger.persistence.error("""
        \(operation, privacy: .public): storeFailed \(type, privacy: .public) \
        \(error.localizedDescription, privacy: .private)
        """)
        return .storeFailed(detail: "\(operation): \(type) \(error.localizedDescription)")
    }
}
