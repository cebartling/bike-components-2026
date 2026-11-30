@testable import BikeComponentsStrava
import Foundation
import Synchronization

/// An in-memory `TokenKeychain` that can be told to fail its reads or writes (ADR-0012).
final class FakeTokenKeychain: TokenKeychain {
    private struct State {
        var data: Data?
        var readError: KeychainError?
        var writeError: KeychainError?
        var writes = 0
    }

    private let state: Mutex<State>

    init(data: Data?) {
        state = Mutex(State(data: data))
    }

    /// The item's data, as a later read would find it.
    var data: Data? {
        state.withLock { $0.data }
    }

    /// Writes attempted, failed ones included.
    var writes: Int {
        state.withLock { $0.writes }
    }

    /// Makes every later read throw `error`, or stops failing reads when `nil`.
    func failReads(with error: KeychainError?) {
        state.withLock { $0.readError = error }
    }

    /// Makes every later write throw `error`, or stops failing writes when `nil`.
    func failWrites(with error: KeychainError?) {
        state.withLock { $0.writeError = error }
    }

    func read() throws(KeychainError) -> Data? {
        let (data, error) = state.withLock { ($0.data, $0.readError) }
        if let error {
            throw error
        }
        return data
    }

    func write(_ data: Data) throws(KeychainError) {
        let error = state.withLock { state -> KeychainError? in
            state.writes += 1
            if state.writeError == nil {
                state.data = data
            }
            return state.writeError
        }
        if let error {
            throw error
        }
    }
}
