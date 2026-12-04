import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `BikeRepository`. It records every call and can be told to fail a method
/// every time it is called. A merge whose winner is stored gives the winner the name
/// `BikeMerge.keptName(in:)` picks and deletes the losers: names are the only app-owned data yet.
package final class FakeBikeRepository: BikeRepository {
    package enum Method: Sendable, Hashable {
        case bikes, merge, unlinkAll, insert, save, rename, delete
    }

    private struct State {
        var bikes: [Bike]
        var calls: [Method] = []
    }

    private let state: Mutex<State>
    private let failures: [Method: RepositoryError]

    package init(bikes: [Bike], failures: [Method: RepositoryError]) {
        state = Mutex(State(bikes: bikes))
        self.failures = failures
    }

    /// The bikes in the fake store, in the order they were given.
    package var storedBikes: [Bike] {
        state.withLock { $0.bikes }
    }

    /// Every call, in order, including the ones that failed.
    package var calls: [Method] {
        state.withLock { $0.calls }
    }

    package func bikes() async throws(RepositoryError) -> [Bike] {
        try perform(.bikes) { $0 }
    }

    package func merge(_ merges: [BikeMerge]) async throws(RepositoryError) {
        try perform(.merge) { bikes in
            let stored = Dictionary(bikes.map { ($0.id, $0) }) { first, _ in first }
            let applied = merges.filter { stored[$0.winner] != nil }
            let names = Dictionary(applied.map { ($0.winner, $0.keptName(in: stored)) }) { first, _ in first }
            let losers = Set(applied.flatMap(\.losers))
            bikes = bikes.compactMap { bike in
                if losers.contains(bike.id) {
                    return nil
                }
                guard let name = names[bike.id] else { return bike }
                return Bike(id: bike.id, gearID: bike.gearID, name: name)
            }
        }
    }

    package func unlinkAll() async throws(RepositoryError) {
        try perform(.unlinkAll) { bikes in
            bikes = bikes.map { Bike(id: $0.id, gearID: nil, name: $0.name) }
        }
    }

    package func insert(_ bike: Bike) async throws(RepositoryError) {
        try perform(.insert) { (bikes: inout [Bike]) throws(RepositoryError) in
            try Self.checkGearID(of: bike, in: bikes)
            bikes.append(bike)
        }
    }

    package func save(_ bike: Bike) async throws(RepositoryError) -> BikeSaveOutcome {
        try perform(.save) { (bikes: inout [Bike]) throws(RepositoryError) -> BikeSaveOutcome in
            guard bikes.contains(where: { $0.id == bike.id }) else { return .gone }
            try Self.checkGearID(of: bike, in: bikes)
            // Every bike with the UUID, like the store, which updates every record holding it.
            bikes = bikes.map { $0.id == bike.id ? bike : $0 }
            return .saved
        }
    }

    package func rename(_ id: UUID, to name: String?) async throws(RepositoryError) -> BikeSaveOutcome {
        try perform(.rename) { bikes in
            guard bikes.contains(where: { $0.id == id }) else { return .gone }
            bikes = bikes.map { $0.id == id ? Bike(id: id, gearID: $0.gearID, name: name) : $0 }
            return .saved
        }
    }

    package func delete(_ id: UUID) async throws(RepositoryError) {
        try perform(.delete) { bikes in
            bikes.removeAll { $0.id == id }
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
        _ change: (inout [Bike]) throws(RepositoryError) -> T,
    ) throws(RepositoryError) -> T {
        let failure = failures[method]
        return try state.withLock { (state: inout State) throws(RepositoryError) -> T in
            state.calls.append(method)
            if let failure {
                throw failure
            }
            return try change(&state.bikes)
        }
    }
}
