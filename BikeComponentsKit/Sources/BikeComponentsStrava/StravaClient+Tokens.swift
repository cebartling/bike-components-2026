import BikeComponentsCore
import Foundation
import os

/// API requests with the stored tokens (ADR-0011, ADR-0025).
extension StravaClient {
    /// Sends an authenticated `GET` with the store's access token. A `401` gets one refresh and
    /// one retry; a second `401` marks the tokens rejected and is `authorizationRejected`.
    /// Anything thrown while the task is cancelled is `cancelled` (ADR-0011).
    @concurrent
    func get<T: Decodable>(
        _ type: T.Type,
        from endpoint: StravaEndpoint,
        tokens: TokenStore,
    ) async throws(SourceError) -> T {
        let token: String
        do {
            token = try await tokens.accessToken()
        } catch {
            throw Task.isCancelled ? cancelled(endpoint, "while getting a token") : error
        }
        do {
            return try await get(type, from: endpoint, token: token)
        } catch .authorizationRejected {
            // A cancelled request isn't retried, so it doesn't rotate the tokens either.
            if Task.isCancelled {
                throw cancelled(endpoint, "after HTTP 401")
            }
            Logger.strava.notice("\(endpoint.template, privacy: .public): HTTP 401; refreshing the token and retrying")
        }
        let retryToken: String
        do {
            retryToken = try await tokens.tokenAfterUnauthorized(token)
        } catch {
            throw Task.isCancelled ? cancelled(endpoint, "while refreshing after HTTP 401") : error
        }
        do {
            return try await get(type, from: endpoint, token: retryToken)
        } catch .authorizationRejected {
            if Task.isCancelled {
                throw cancelled(endpoint, "after HTTP 401 on the retry")
            }
            await tokens.reject(retryToken)
            Logger.strava.error("""
            \(endpoint.template, privacy: .public) retry after a refresh: authorizationRejected HTTP 401
            """)
            throw .authorizationRejected
        }
    }

    /// Logs the cancellation once, where it is mapped (ADR-0016), and returns it.
    private func cancelled(_ endpoint: StravaEndpoint, _ moment: String) -> SourceError {
        Logger.strava.info("\(endpoint.template, privacy: .public): cancelled \(moment, privacy: .public)")
        return .cancelled
    }
}
