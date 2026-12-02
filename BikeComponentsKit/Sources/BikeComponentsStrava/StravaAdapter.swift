import BikeComponentsCore
import Foundation

/// The Strava adapter's ports, built once by the composition root (ADR-0010, ADR-0025). They
/// share one token store and one client, so a refresh made for one port serves the others and
/// only one refresh runs at a time.
public struct StravaAdapter: Sendable {
    public let connection: any SourceConnection
    public let bikes: any BikeSource
    public let rides: any RideSource

    /// Over the device's Keychain item. The composition root passes an ephemeral session's
    /// transport, `{ Date.now }` and `{ try await Task.sleep(for: $0) }` (ADR-0011).
    public init(
        configuration: StravaConfiguration,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
    ) {
        self.init(
            keychain: SystemTokenKeychain(),
            configuration: configuration,
            transport: transport,
            now: now,
            sleep: sleep,
        )
    }

    init(
        keychain: any TokenKeychain,
        configuration: StravaConfiguration,
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
    ) {
        let client = StravaClient(transport: transport, configuration: configuration, now: now, sleep: sleep)
        let tokens = TokenStore(keychain: keychain, client: client, now: now)
        connection = StravaConnection(tokens: tokens, client: client)
        bikes = StravaBikeSource(tokens: tokens, client: client)
        rides = StravaRideSource(tokens: tokens, client: client)
    }
}
