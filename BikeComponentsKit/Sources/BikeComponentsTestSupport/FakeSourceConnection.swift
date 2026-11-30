import BikeComponentsCore
import Synchronization

/// An in-memory `SourceConnection` holding whether tokens are stored. It records every call
/// and can be told to fail a method every time it is called.
package final class FakeSourceConnection: SourceConnection {
    package enum Method: Sendable, Hashable {
        case revoke, deleteTokens
    }

    private struct State {
        var hasTokens: Bool
        var calls: [Method] = []
    }

    private let state: Mutex<State>
    private let failures: [Method: SourceError]

    package init(hasTokens: Bool, failures: [Method: SourceError]) {
        state = Mutex(State(hasTokens: hasTokens))
        self.failures = failures
    }

    package var hasTokens: Bool {
        state.withLock { $0.hasTokens }
    }

    /// Every call, in order, including the ones that failed.
    package var calls: [Method] {
        state.withLock { $0.calls }
    }

    package func revoke() async throws(SourceError) {
        try perform(.revoke) { (state: inout State) throws(SourceError) in
            if !state.hasTokens {
                throw .notConnected
            }
        }
    }

    package func deleteTokens() async throws(SourceError) {
        try perform(.deleteTokens) { $0.hasTokens = false }
    }

    private func perform(
        _ method: Method,
        _ change: (inout State) throws(SourceError) -> Void,
    ) throws(SourceError) {
        let failure = failures[method]
        try state.withLock { (state: inout State) throws(SourceError) in
            state.calls.append(method)
            if let failure {
                throw failure
            }
            try change(&state)
        }
    }
}
