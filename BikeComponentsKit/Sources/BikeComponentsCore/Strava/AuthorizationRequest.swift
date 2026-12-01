import Foundation

/// A Strava sign-in to run in the web authentication session (ADR-0025). The adapter makes a new
/// one for each sign-in, and `connect` checks the callback against it.
public struct AuthorizationRequest: Sendable, Equatable {
    /// The page the sign-in opens.
    package let url: URL
    /// The `https` callback that returns to the session.
    package let callbackHost: String
    package let callbackPath: String
    /// The random value the callback must carry back.
    package let state: String

    package init(url: URL, callbackHost: String, callbackPath: String, state: String) {
        self.url = url
        self.callbackHost = callbackHost
        self.callbackPath = callbackPath
        self.state = state
    }
}
