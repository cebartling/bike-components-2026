import BikeComponentsCore
import os

/// This device's Strava connection: its stored tokens and Strava's authorization (ADR-0025).
/// `authorizationRequest()`, `connect` and `status()` join when their first caller does.
struct StravaConnection: SourceConnection {
    let tokens: TokenStore
    let client: StravaClient

    /// Revokes with the stored refresh token, which stays valid until it is rotated, unlike a
    /// possibly stale access token (ADR-0025). Keeps the tokens: a disconnect deletes them last.
    func revoke() async throws(SourceError) {
        let refreshToken: String
        do {
            refreshToken = try await tokens.refreshTokenForRevoke()
        } catch {
            // ADR-0011: anything thrown while the task is cancelled is `cancelled`.
            guard Task.isCancelled else { throw error }
            Logger.strava.info("POST /v1/bike-components/revoke: cancelled while reading the tokens")
            throw .cancelled
        }
        try await client.revoke(token: refreshToken)
        Logger.strava.notice("Strava authorization revoked")
    }

    func deleteTokens() async throws(SourceError) {
        try await tokens.deleteTokens()
    }
}
