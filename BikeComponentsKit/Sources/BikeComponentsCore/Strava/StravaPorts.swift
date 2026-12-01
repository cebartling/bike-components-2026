import Foundation

/// Reads the athlete's bikes from Strava (ADR-0025).
public protocol BikeSource: Sendable {
    /// Every bike on the athlete's profile, with its gear details.
    func bikes() async throws(SourceError) -> [StravaBike]
}

/// Reads the athlete's activities from Strava, one page at a time (ADR-0025).
public protocol RideSource: Sendable {
    /// One page of activities of every sport type, newest first, starting strictly before
    /// `before` (from the newest when `nil`), at most `pageSize` of them.
    func activities(before: Date?, pageSize: Int) async throws(SourceError) -> [StravaActivity]
}

/// The per-device cache of Strava data (ADR-0024, ADR-0025). Implementations apply
/// `StravaSnapshot`'s rules; each method is one write.
public protocol StravaCache: Sendable {
    func load() async throws(RepositoryError) -> StravaSnapshot
    /// `StravaSnapshot.saveBikes(_:seenBy:)`.
    func saveBikes(_ bikes: [StravaBike], seenBy: Date) async throws(RepositoryError)
    /// `StravaSnapshot.saveRides(_:seenBy:resumeBefore:)`: one page and its resume point.
    func saveRides(_ rides: [StravaActivity], seenBy: Date, resumeBefore: Date) async throws(RepositoryError)
    /// `StravaSnapshot.completeSync(startedAt:)`.
    func completeSync(startedAt: Date) async throws(RepositoryError)
    /// `StravaSnapshot.purge(olderThan:)`.
    func purge(olderThan cutoff: Date) async throws(RepositoryError)
    /// Deletes every bike, ride and the sync state.
    func deleteAll() async throws(RepositoryError)
}

/// This device's Strava connection: its stored tokens and Strava's authorization (ADR-0025).
public protocol SourceConnection: Sendable {
    /// Revokes the app's authorization with Strava, keeping the stored tokens.
    /// Throws `notConnected` when no tokens are stored.
    func revoke() async throws(SourceError)
    /// Deletes the stored tokens. Deleting tokens that aren't stored succeeds.
    func deleteTokens() async throws(SourceError)
    /// Whether this device can read Strava, from the stored tokens alone (no request).
    func status() async -> ConnectionStatus
}
