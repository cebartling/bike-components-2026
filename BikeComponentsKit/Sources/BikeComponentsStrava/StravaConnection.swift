import BikeComponentsCore
import Foundation
import os

/// This device's Strava connection: its stored tokens and Strava's authorization (ADR-0025).
struct StravaConnection: SourceConnection {
    /// The scopes bikes and rides are read with (ADR-0023); `read` is Strava's default.
    private static let requiredScopes: Set<String> = ["profile:read_all", "activity:read_all"]

    let tokens: TokenStore
    let client: StravaClient

    func authorizationRequest() async -> AuthorizationRequest {
        let host = client.configuration.brokerHost
        let state = Self.randomState()
        guard let url = BrokerEndpoint.authorizeURL(host: host, state: state) else {
            // `StravaConfiguration` accepts only hosts the broker's URLs can use.
            Logger.strava.fault("GET /v1/bike-components/authorize: invalid URL")
            preconditionFailure("StravaConfiguration accepted a broker host the authorize URL can't use")
        }
        return AuthorizationRequest(
            url: url,
            callbackHost: host,
            callbackPath: BrokerEndpoint.callbackPath,
            state: state,
        )
    }

    /// Never logs the callback, its code or its state (ADR-0016).
    func connect(callback: URL, request: AuthorizationRequest) async throws(SourceError) {
        // ADR-0011: anything thrown while cancelled is `cancelled`, so check before the callback.
        if Task.isCancelled {
            Logger.strava.info("Strava sign-in: cancelled before reading the callback")
            throw .cancelled
        }
        let query = Self.queryValues(of: callback)
        // Checked before `state`: nothing is saved either way, and a denial is the user's choice,
        // not an error, whether or not Strava returns the state with it.
        if query["error"] == "access_denied" {
            Logger.strava.info("Strava sign-in: cancelled, the user denied access")
            throw .cancelled
        }
        guard query["state"] == request.state, let code = query["code"], !code.isEmpty else {
            Logger.strava.error("Strava sign-in: invalidCallback, wrong state or no code")
            throw .invalidCallback
        }
        let scopes = (query["scope"] ?? "").split(separator: ",").map(String.init)
        // Checked before the exchange, so no tokens exist to drop and nothing is revoked: a revoke
        // would disconnect the athlete's other devices too (ADR-0025).
        guard Self.requiredScopes.isSubset(of: scopes) else {
            Logger.strava.notice("Strava sign-in: missingScopes, granted \(scopes.count, privacy: .public) scopes")
            throw .missingScopes
        }
        let response = try await client.exchange(code: code)
        try await tokens.replaceTokens(with: StoredTokens(
            accessToken: response.accessToken,
            refreshToken: response.refreshToken,
            expiresAt: Date(timeIntervalSince1970: TimeInterval(response.expiresAt)),
            scopes: scopes,
            rejected: false,
        ))
        Logger.strava.notice("Strava connected")
    }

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

    /// 32 random bytes, base64url without padding (ADR-0025). `SystemRandomNumberGenerator` is
    /// cryptographically secure on Apple platforms.
    private static func randomState() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0 ..< 32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }

    /// The callback's query values by name; the first of a repeated name wins.
    private static func queryValues(of callback: URL) -> [String: String] {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return items.reduce(into: [:]) { values, item in
            if values[item.name] == nil, let value = item.value {
                values[item.name] = value
            }
        }
    }
}
