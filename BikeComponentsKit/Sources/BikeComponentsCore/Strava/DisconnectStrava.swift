/// Why a disconnect stopped before deleting everything; the tokens are still stored, so it
/// can run again (ADR-0025).
package enum DisconnectError: Error, Sendable, Equatable {
    /// Deleting the tokens failed, or the revoke was cancelled before anything was deleted.
    case source(SourceError)
    case repository(RepositoryError)
}

/// How a disconnect that deleted everything ended (ADR-0025).
package enum DisconnectOutcome: Sendable, Equatable {
    case revoked
    /// Strava's authorization may remain: the user removes the app in Strava's settings.
    case revokeFailed(SourceError)
}

/// Disconnects this device from Strava: revokes the authorization, then deletes this device's
/// Strava data, the tokens last (ADR-0024, ADR-0025). Every step can run again.
///
/// Clearing every bike's gear ID joins as the step before the tokens with `BikeRepository` (#4).
package struct DisconnectStrava: Sendable {
    private let connection: any SourceConnection
    private let cache: any StravaCache

    package init(connection: any SourceConnection, cache: any StravaCache) {
        self.connection = connection
        self.cache = cache
    }

    /// A failed revoke doesn't stop the local deletion: the user's request is honored on the
    /// device either way. A cancelled one deletes nothing.
    package func run() async throws(DisconnectError) -> DisconnectOutcome {
        var outcome = DisconnectOutcome.revoked
        do {
            try await connection.revoke()
        } catch .cancelled {
            throw .source(.cancelled)
        } catch {
            outcome = .revokeFailed(error)
        }

        do {
            try await cache.deleteAll()
        } catch {
            throw .repository(error)
        }
        do {
            try await connection.deleteTokens()
        } catch {
            throw .source(error)
        }
        return outcome
    }
}
