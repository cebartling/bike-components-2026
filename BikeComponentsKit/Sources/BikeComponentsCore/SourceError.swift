import Foundation

/// Why a call to a Strava port failed (ADR-0011).
package enum SourceError: Error, Sendable, Equatable {
    /// This device holds no Strava tokens.
    case notConnected
    /// Strava refused the stored tokens (a refused refresh, or a `401` after a refresh and retry);
    /// reconnecting fixes it. Scopes the user didn't grant are `missingScopes`.
    case authorizationRejected
    /// A Strava rate limit was reached; requests work again after `resetsAt`.
    case rateLimited(resetsAt: Date)
    /// The device has no usable network connection.
    case offline
    /// Strava couldn't be reached or answered with an error.
    case unavailable(detail: String)
    /// Strava's answer couldn't be read as the expected data.
    case unreadableResponse(detail: String)
    /// The caller's task was cancelled.
    case cancelled
    /// The sign-in callback didn't match the request (wrong `state`) or held no code (ADR-0025).
    case invalidCallback
    /// The user didn't grant the scopes the app needs, so reading bikes and rides would fail (ADR-0025).
    case missingScopes
}
