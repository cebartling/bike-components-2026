import BikeComponentsCore
import Foundation
import Observation

/// The connect sheet (ADR-0025): the view asks for the sign-in, runs the web authentication
/// session with it, and hands the result back here. The connect itself runs as `SyncModel`'s
/// work, which syncs once it succeeds.
@Observable
public final class ConnectStravaModel {
    /// Why a connect didn't happen, for the sheet's alert (ADR-0011). Never a cancellation.
    enum Failure: Equatable {
        /// The connection refused the callback, or couldn't exchange or save it.
        case source(SourceError)
        /// The web authentication session failed with something other than a cancel.
        case signInFailed(detail: String)
        /// A disconnect was running, so nothing was connected. Connecting again once it ends works.
        case disconnecting
    }

    /// From asking for the sign-in until its result is handled, so the sheet doesn't start another.
    private(set) var isConnecting = false
    private(set) var failure: Failure?

    private let connection: any SourceConnection
    private let syncModel: SyncModel

    public init(connection: any SourceConnection, syncModel: SyncModel) {
        self.connection = connection
        self.syncModel = syncModel
    }

    /// The sign-in for the view's web authentication session. Clears the last failure.
    ///
    /// The view calls `connect(_:request:)` exactly once after each call, with every way the
    /// session can end mapped to a `ConnectResult`: only that clears `isConnecting`.
    func authorizationRequest() async -> AuthorizationRequest {
        failure = nil
        isConnecting = true
        return await connection.authorizationRequest()
    }

    /// Handles how the sign-in for `request` ended, and answers whether the sheet closes
    /// (`if await model.connect(result, request: request) { dismiss() }`, ADR-0014).
    func connect(_ result: ConnectResult, request: AuthorizationRequest) async -> Bool {
        defer { isConnecting = false }
        switch result {
        case .cancelled:
            return false
        case let .failed(detail):
            failure = .signInFailed(detail: detail)
            return false
        case let .callback(url):
            switch await syncModel.connect(callback: url, request: request) {
            case .connected:
                return true
            case .dropped:
                failure = .disconnecting
                return false
            case .failed(.cancelled):
                // ADR-0011: a cancellation is no failure; the sheet is as it was.
                return false
            case let .failed(error):
                failure = .source(error)
                return false
            }
        }
    }

    /// The alert was closed.
    func dismissFailure() {
        failure = nil
    }
}
