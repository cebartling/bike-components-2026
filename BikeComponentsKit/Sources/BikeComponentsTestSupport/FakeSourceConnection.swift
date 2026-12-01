import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `SourceConnection` holding the connection's status. It records every call
/// and can be told to fail a method every time it is called.
package final class FakeSourceConnection: SourceConnection {
    package enum Method: Sendable, Hashable {
        case connect, revoke, deleteTokens
    }

    /// The sign-in every `authorizationRequest()` returns. Its URL is a literal that parses.
    package static let request = AuthorizationRequest(
        url: URL(string: "https://broker.invalid/v1/bike-components/authorize?state=invented-state")!,
        callbackHost: "broker.invalid",
        callbackPath: "/v1/bike-components/callback",
        state: "invented-state",
    )

    private struct State {
        var status: ConnectionStatus
        var calls: [Method] = []
    }

    private let state: Mutex<State>
    private let failures: [Method: SourceError]
    private let revoking = Mutex<(@Sendable () async -> Void)?>(nil)
    private let connecting = Mutex<(@Sendable () async -> Void)?>(nil)

    package init(status: ConnectionStatus, failures: [Method: SourceError]) {
        state = Mutex(State(status: status))
        self.failures = failures
    }

    /// Whether tokens are stored, refused ones included.
    package var hasTokens: Bool {
        state.withLock { $0.status != .notConnected }
    }

    /// Every call, in order, including the ones that failed.
    package var calls: [Method] {
        state.withLock { $0.calls }
    }

    /// Runs `action` at the start of every `revoke()`, so a test can act while a disconnect runs.
    package func whileRevoking(_ action: @escaping @Sendable () async -> Void) {
        revoking.withLock { $0 = action }
    }

    /// Runs `action` at the start of every `connect`, so a test can act while a connect runs.
    package func whileConnecting(_ action: @escaping @Sendable () async -> Void) {
        connecting.withLock { $0 = action }
    }

    package func authorizationRequest() async -> AuthorizationRequest {
        Self.request
    }

    /// Connects whatever the callback holds: the adapter's callback rules are tested there.
    package func connect(callback _: URL, request _: AuthorizationRequest) async throws(SourceError) {
        if let action = connecting.withLock({ $0 }) {
            await action()
        }
        try perform(.connect) { $0.status = .connected }
    }

    package func revoke() async throws(SourceError) {
        if let action = revoking.withLock({ $0 }) {
            await action()
        }
        try perform(.revoke) { (state: inout State) throws(SourceError) in
            if state.status == .notConnected {
                throw .notConnected
            }
        }
    }

    package func deleteTokens() async throws(SourceError) {
        try perform(.deleteTokens) { $0.status = .notConnected }
    }

    /// Not recorded in `calls`: it reads, like the adapter's, without a request.
    package func status() async -> ConnectionStatus {
        state.withLock { $0.status }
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
