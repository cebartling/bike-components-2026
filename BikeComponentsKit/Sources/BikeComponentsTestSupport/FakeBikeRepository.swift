import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `BikeRepository`. It records every call and can be told to fail a method
/// every time it is called. A merge deletes the losers of each merge whose winner is stored:
/// there is no app-owned data to move yet.
package final class FakeBikeRepository: BikeRepository {
    package enum Method: Sendable, Hashable {
        case bikes, merge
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
            let stored = Set(bikes.map(\.id))
            let losers = Set(merges.filter { stored.contains($0.winner) }.flatMap(\.losers))
            bikes.removeAll { losers.contains($0.id) }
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
