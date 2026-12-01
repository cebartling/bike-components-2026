import Foundation

/// How the web authentication session ended, as the connect sheet's view hands it to its model
/// (ADR-0025). The model never sees AuthenticationServices (ADR-0008).
enum ConnectResult: Equatable {
    /// The broker's callback, with the authorization's `state`, `code` and `scope`.
    case callback(URL)
    /// The user closed the sign-in (`canceledLogin`).
    case cancelled
    /// Any other error of the session, its code by name.
    case failed(detail: String)
}
