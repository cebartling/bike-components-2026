/// Whether this device can read Strava (ADR-0025).
package enum ConnectionStatus: Sendable, Equatable {
    /// No tokens are stored.
    case notConnected
    case connected
    /// Strava refused the stored tokens; the user has to connect again.
    case needsReconnect
}
