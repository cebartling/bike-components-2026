import BikeComponentsCore
import os

/// This device's Strava connection: its stored tokens and Strava's authorization (ADR-0025).
/// `authorizationRequest()` and `connect` join when their first caller does.
struct StravaConnection: SourceConnection {
    let tokens: TokenStore
    let client: StravaClient

    /// Revokes with the stored refresh token, which stays valid until it is rotated, unlike a
    /// possibly stale access token (ADR-0025). Keeps the tokens: a disconnect deletes them last.
    ///
    /// Relies on `SyncModel` running a disconnect alone (ADR-0025): a refresh that started while
    /// the revoke is in flight would rotate the token it sends, so the revoke would deauthorize
    /// nothing and still succeed. No request may run beside a disconnect.
    func revoke() async throws(SourceError) {
        let refreshToken = try await tokens.refreshTokenForRevoke()
        try await client.revoke(token: refreshToken)
        Logger.strava.notice("Strava authorization revoked")
    }

    func deleteTokens() async throws(SourceError) {
        try await tokens.deleteTokens()
    }

    func status() async -> ConnectionStatus {
        await tokens.status()
    }
}
