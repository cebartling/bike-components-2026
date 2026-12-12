import BikeComponentsCore
import Foundation
import os
import SwiftData

/// The app's SwiftData store behind every repository port (ADR-0007): `BikeRepository` here,
/// `ComponentRepository` in `AppDataStore+Components.swift`.
///
/// A plain actor, not `@ModelActor`, which ran on the main thread when called from the main
/// actor: its methods run on the actor's own executor, off the caller's. It creates its one
/// context in its initializer, without autosave, and keeps the container so the store stays
/// open. Every write saves once before it returns; a failed save rolls the context back, so
/// the next call starts from the store as it was.
actor AppDataStore: BikeRepository {
    private let container: ModelContainer
    let context: ModelContext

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
        var moved = 0
        for merge in merges {
            // Another device's changes can arrive after `bikes()`: a merge whose winner is gone
            // waits for the next reconciliation, and a loser that is gone is ignored.
            guard let winner = byID[merge.winner] else { continue }
            winner.name = merge.keptName(in: stored)
            for loser in merge.losers.compactMap({ byID[$0] }) {
                // Moved before the loser is deleted, which would leave them without a bike
                // (`.nullify`). Service records belong to components, so they stay (ADR-0034).
                for installation in loser.installations ?? [] {
                    installation.bike = winner
                    moved += 1
                }
                context.delete(loser)
                deleted += 1
            }
        }
        try save("merge")
        Logger.persistence.notice("""
        Bikes merged: \(merges.count, privacy: .public) merges, \(deleted, privacy: .public) duplicates deleted, \
        \(moved, privacy: .public) installations moved \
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

    func insert(_ bike: Bike) throws(RepositoryError) {
        try checkGearID(of: bike, in: fetchBikes())
        context.insert(BikeRecord(uuid: bike.id, gearID: bike.gearID, name: bike.name))
        try save("insert")
        Logger.persistence.info("Bike inserted: \(bike.id.uuidString, privacy: .private(mask: .hash))")
    }

    /// Never inserts (ADR-0031), and assigns only the fields that changed: an assignment marks a
    /// record changed even when the value is the same, and every changed record is exported to
    /// CloudKit again.
    func save(_ bike: Bike) throws(RepositoryError) -> BikeSaveOutcome {
        let records = try fetchBikes()
        let matching = records.filter { $0.uuid == bike.id }
        guard !matching.isEmpty else {
            Logger.persistence.info("Bike save: gone \(bike.id.uuidString, privacy: .private(mask: .hash))")
            return .gone
        }
        try checkGearID(of: bike, in: records)
        for record in matching {
            if record.gearID != bike.gearID {
                record.gearID = bike.gearID
            }
            if record.name != bike.name {
                record.name = bike.name
            }
        }
        try save("save")
        Logger.persistence.info("Bike saved: \(bike.id.uuidString, privacy: .private(mask: .hash))")
        return .saved
    }

    /// Assigns the name only, and only where it changed, for the same reason as `save(_:)`. The
    /// name is normalized by `Bike`'s initializer, the one place its rule lives (ADR-0026).
    func rename(_ id: UUID, to name: String?) throws(RepositoryError) -> BikeSaveOutcome {
        let matching = try fetchBikes().filter { $0.uuid == id }
        guard !matching.isEmpty else {
            Logger.persistence.info("Bike rename: gone \(id.uuidString, privacy: .private(mask: .hash))")
            return .gone
        }
        let name = Bike(id: id, gearID: nil, name: name).name
        for record in matching where record.name != name {
            record.name = name
        }
        try save("rename")
        Logger.persistence.info("Bike renamed: \(id.uuidString, privacy: .private(mask: .hash))")
        return .saved
    }

    /// Deletes the bike with the components on it, as Core reads them, and their installations
    /// and service records (`.cascade`), and every other installation on it, explicitly: the
    /// bike's rule is `.nullify` (ADR-0031, ADR-0034). The other components lose their
    /// installations on it through Core's rule, written like a change, so their other
    /// installations are written as Core read them. An installation waiting for its bike isn't
    /// on it in the store, so it stays (ADR-0009).
    func delete(_ id: UUID) throws(RepositoryError) {
        let bikes = try fetchBikes()
        let matching = bikes.filter { $0.uuid == id }
        guard !matching.isEmpty else {
            Logger.persistence.info("Bike delete: gone \(id.uuidString, privacy: .private(mask: .hash))")
            return
        }
        let installations = matching.flatMap { $0.installations ?? [] }
        // Read before anything is deleted, so an unreadable component changes nothing.
        let components = try Set(installations.compactMap(\.component)).map { record throws(RepositoryError) in
            try (record: record, history: Self.history(of: [record]))
        }
        var deletedComponents = 0
        for (record, history) in components {
            if history.bikeID == id {
                context.delete(record)
                deletedComponents += 1
            } else {
                var remaining = history
                for installation in history.installations where installation.bikeID == id {
                    remaining.deleteInstallation(installation.id)
                }
                write(remaining, over: [record], bikes: bikes)
            }
        }
        for installation in installations {
            context.delete(installation)
        }
        for record in matching {
            context.delete(record)
        }
        try save("delete")
        Logger.persistence.info("""
        Bike deleted: \(id.uuidString, privacy: .private(mask: .hash)) with \(deletedComponents, privacy: .public) \
        components and \(installations.count, privacy: .public) installations on it
        """)
    }

    /// ADR-0007's check, in the same actor call as the write: no other bike may hold the bike's
    /// gear ID. Core enforces the rule; the store has no unique constraint (ADR-0009).
    private func checkGearID(of bike: Bike, in records: [BikeRecord]) throws(RepositoryError) {
        guard let gearID = bike.gearID else { return }
        for record in records where record.gearID == gearID && record.uuid != bike.id {
            let holder = try Self.bike(from: record)
            Logger.persistence.notice("""
            Bike write: gearIDTaken, held by \(holder.id.uuidString, privacy: .private(mask: .hash))
            """)
            throw .gearIDTaken(heldBy: holder.id)
        }
    }

    func fetchBikes() throws(RepositoryError) -> [BikeRecord] {
        do {
            return try context.fetch(FetchDescriptor<BikeRecord>())
        } catch {
            throw Self.failure("Store fetch", error)
        }
    }

    func save(_ method: String) throws(RepositoryError) {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw Self.failure("Store save (\(method))", error)
        }
    }

    /// A record that can't make a `Bike` throws: CloudKit's records keep every attribute
    /// optional, so the domain `UUID` can be missing (ADR-0007).
    static func bike(from record: BikeRecord) throws(RepositoryError) -> Bike {
        guard let uuid = record.uuid else {
            Logger.persistence.error("BikeRecord: unreadableRecord, no uuid")
            throw .unreadableRecord(detail: "BikeRecord without a uuid")
        }
        return Bike(id: uuid, gearID: record.gearID, name: record.name)
    }

    /// Logs the failure once, where it is mapped to `storeFailed`, and returns it (ADR-0011,
    /// ADR-0016): the error's type, and its description as private.
    static func failure(_ operation: String, _ error: any Error) -> RepositoryError {
        let type = String(describing: type(of: error))
        Logger.persistence.error("""
        \(operation, privacy: .public): storeFailed \(type, privacy: .public) \
        \(error.localizedDescription, privacy: .private)
        """)
        return .storeFailed(detail: "\(operation): \(type) \(error.localizedDescription)")
    }
}
