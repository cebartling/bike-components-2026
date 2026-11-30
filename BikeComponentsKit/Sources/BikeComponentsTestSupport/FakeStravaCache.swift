import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `StravaCache` that applies Core's cache rules (`StravaSnapshot`) to one
/// snapshot, records every call, and can be told to fail a method every time it is called.
package final class FakeStravaCache: StravaCache {
    package enum Method: Sendable, Hashable {
        case load, saveBikes, saveRides, completeSync, purge, deleteAll
    }

    private struct State {
        var snapshot: StravaSnapshot
        var calls: [Method] = []
    }

    private let state: Mutex<State>
    private let failures: [Method: RepositoryError]

    package init(snapshot: StravaSnapshot, failures: [Method: RepositoryError]) {
        state = Mutex(State(snapshot: snapshot))
        self.failures = failures
    }

    package var snapshot: StravaSnapshot {
        state.withLock { $0.snapshot }
    }

    /// Every call, in order, including the ones that failed.
    package var calls: [Method] {
        state.withLock { $0.calls }
    }

    package func load() async throws(RepositoryError) -> StravaSnapshot {
        try perform(.load) { $0 }
    }

    package func saveBikes(_ bikes: [StravaBike], seenBy: Date) async throws(RepositoryError) {
        try perform(.saveBikes) { $0.saveBikes(bikes, seenBy: seenBy) }
    }

    package func saveRides(_ rides: [StravaActivity], seenBy: Date, resumeBefore: Date) async throws(RepositoryError) {
        try perform(.saveRides) { $0.saveRides(rides, seenBy: seenBy, resumeBefore: resumeBefore) }
    }

    package func completeSync(startedAt: Date) async throws(RepositoryError) {
        try perform(.completeSync) { $0.completeSync(startedAt: startedAt) }
    }

    package func purge(olderThan cutoff: Date) async throws(RepositoryError) {
        try perform(.purge) { $0.purge(olderThan: cutoff) }
    }

    package func deleteAll() async throws(RepositoryError) {
        try perform(.deleteAll) { $0 = .empty }
    }

    private func perform<T>(_ method: Method, _ change: (inout StravaSnapshot) -> T) throws(RepositoryError) -> T {
        let failure = failures[method]
        return try state.withLock { (state: inout State) throws(RepositoryError) -> T in
            state.calls.append(method)
            if let failure {
                throw failure
            }
            return change(&state.snapshot)
        }
    }
}
