import BikeComponentsCore
import Foundation
import os

/// API requests with the stored tokens (ADR-0011, ADR-0025).
extension StravaClient {
    /// Sends an authenticated `GET` with the store's access token. A `401` gets one refresh and
    /// one retry; a second `401` marks the tokens rejected and is `authorizationRejected`.
    @concurrent
    func get<T: Decodable>(
        _ type: T.Type,
        from endpoint: StravaEndpoint,
        tokens: TokenStore,
    ) async throws(SourceError) -> T {
        let token = try await tokens.accessToken()
        do {
            return try await get(type, from: endpoint, token: token)
        } catch .authorizationRejected {
            Logger.strava.notice("\(endpoint.template, privacy: .public): HTTP 401; refreshing the token and retrying")
        }
        let retryToken = try await tokens.tokenAfterUnauthorized(token)
        do {
            return try await get(type, from: endpoint, token: retryToken)
        } catch .authorizationRejected {
            await tokens.reject(retryToken)
            Logger.strava.error("""
            \(endpoint.template, privacy: .public) retry after a refresh: authorizationRejected HTTP 401
            """)
            throw .authorizationRejected
        }
    }
}
