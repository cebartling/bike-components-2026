import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `BikeRepository` over the app data it shares with a `FakeComponentRepository`
/// (ADR-0034). It records every call and can be told to fail a method every time it is called.
/// A merge whose winner is stored gives the winner the name `BikeMerge.keptName(in:)` picks,
/// moves the losers' installations to it and deletes the losers. A delete takes the components
/// on the bike with it, and every other installation on it.
package final class FakeBikeRepository: BikeRepository {
    package enum Method: Sendable, Hashable {
        case bikes, merge, unlinkAll, insert, save, rename, delete
    }

    private let data: FakeAppData
    private let failures: [Method: RepositoryError]
    private let recordedCalls = Mutex<[Method]>([])

    package init(data: FakeAppData, failures: [Method: RepositoryError]) {
        self.data = data
        self.failures = failures
    }

    /// Over app data holding `bikes` and no components.
    package convenience init(bikes: [Bike], failures: [Method: RepositoryError]) {
        self.init(
            data: FakeAppData(bikes: bikes, components: [], installations: [], serviceRecords: []),
            failures: failures,
        )
    }

    /// The bikes in the fake store, in the order they were given.
    package var storedBikes: [Bike] {
        data.withRecords { $0.bikes }
    }

    /// Every call, in order, including the ones that failed.
    package var calls: [Method] {
        recordedCalls.withLock { $0 }
    }

    package func bikes() async throws(RepositoryError) -> [Bike] {
        try perform(.bikes) { $0.bikes }
    }

    package func merge(_ merges: [BikeMerge]) async throws(RepositoryError) {
        try perform(.merge) { records in
            let stored = Dictionary(records.bikes.map { ($0.id, $0) }) { first, _ in first }
            let applied = merges.filter { stored[$0.winner] != nil }
            let names = Dictionary(applied.map { ($0.winner, $0.keptName(in: stored)) }) { first, _ in first }
            // Only stored losers' installations move: one whose bike hasn't arrived can't be found
            // by it in the store.
            let winners = Dictionary(applied.flatMap { merge in
                merge.losers.filter { stored[$0] != nil }.map { ($0, merge.winner) }
            }) { first, _ in first }
            records.installations = records.installations.map { installation in
                guard let winner = winners[installation.bikeID] else { return installation }
                return Installation(
                    id: installation.id,
                    componentID: installation.componentID,
                    bikeID: winner,
                    start: installation.start,
                    end: installation.end,
                )
            }
            let losers = Set(applied.flatMap(\.losers))
            records.bikes = records.bikes.compactMap { bike in
                if losers.contains(bike.id) {
                    return nil
                }
                guard let name = names[bike.id] else { return bike }
                return Bike(id: bike.id, gearID: bike.gearID, name: name)
            }
        }
    }

    package func unlinkAll() async throws(RepositoryError) {
        try perform(.unlinkAll) { records in
            records.bikes = records.bikes.map { Bike(id: $0.id, gearID: nil, name: $0.name) }
        }
    }

    package func insert(_ bike: Bike) async throws(RepositoryError) {
        try perform(.insert) { (records: inout FakeAppData.Records) throws(RepositoryError) in
            try Self.checkGearID(of: bike, in: records.bikes)
            records.bikes.append(bike)
        }
    }

    package func save(_ bike: Bike) async throws(RepositoryError) -> BikeSaveOutcome {
        try perform(.save) { (records: inout FakeAppData.Records) throws(RepositoryError) -> BikeSaveOutcome in
            guard records.holds(bike: bike.id) else { return .gone }
            try Self.checkGearID(of: bike, in: records.bikes)
            // Every bike with the UUID, like the store, which updates every record holding it.
            records.bikes = records.bikes.map { $0.id == bike.id ? bike : $0 }
            return .saved
        }
    }

    package func rename(_ id: UUID, to name: String?) async throws(RepositoryError) -> BikeSaveOutcome {
        try perform(.rename) { records in
            guard records.holds(bike: id) else { return .gone }
            records.bikes = records.bikes.map { $0.id == id ? Bike(id: id, gearID: $0.gearID, name: name) : $0 }
            return .saved
        }
    }

    /// The components on the bike, as Core reads them, go with their installations and service
    /// records; the other components lose their installations on it through Core's rule, written
    /// like a change, so their other installations stay as Core read them (ADR-0031, ADR-0034).
    package func delete(_ id: UUID) async throws(RepositoryError) {
        try perform(.delete) { records in
            // Installations waiting for a bike can't be found by it in the store until it arrives.
            guard records.holds(bike: id) else { return }
            let histories = records.histories()
            let onBike = Set(histories.filter { $0.bikeID == id }.map(\.component.id))
            for var history in histories where !onBike.contains(history.component.id) {
                let onDeletedBike = history.installations.filter { $0.bikeID == id }
                guard !onDeletedBike.isEmpty else { continue }
                for installation in onDeletedBike {
                    history.deleteInstallation(installation.id)
                }
                records.write(history)
            }
            records.components.removeAll { onBike.contains($0.id) }
            records.installations.removeAll { onBike.contains($0.componentID) || $0.bikeID == id }
            records.serviceRecords.removeAll { onBike.contains($0.componentID) }
            records.bikes.removeAll { $0.id == id }
        }
    }

    /// The store's rule (ADR-0007): no other bike may hold the bike's gear ID.
    private static func checkGearID(of bike: Bike, in bikes: [Bike]) throws(RepositoryError) {
        guard let gearID = bike.gearID,
              let holder = bikes.first(where: { $0.gearID == gearID && $0.id != bike.id })
        else { return }
        throw .gearIDTaken(heldBy: holder.id)
    }

    private func perform<T>(
        _ method: Method,
        _ body: (inout FakeAppData.Records) throws(RepositoryError) -> T,
    ) throws(RepositoryError) -> T {
        recordedCalls.withLock { $0.append(method) }
        if let failure = failures[method] {
            throw failure
        }
        return try data.withRecords(body)
    }
}
