import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `BikeRepository`. It records every call and can be told to fail a method
/// every time it is called. A merge whose winner is stored gives the winner the name
/// `BikeMerge.keptName(in:)` picks and deletes the losers: names are the only app-owned data yet.
package final class FakeBikeRepository: BikeRepository {
    package enum Method: Sendable, Hashable {
        case bikes, merge, unlinkAll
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

    private func perform<T>(_ method: Method, _ change: (inout [Bike]) -> T) throws(RepositoryError) -> T {
        let failure = failures[method]
        return try state.withLock { (state: inout State) throws(RepositoryError) -> T in
            state.calls.append(method)
            if let failure {
                throw failure
            }
            return change(&state.bikes)
        }
    }
}
