@testable import BikeComponentsStrava
import Foundation

/// Stored tokens, the broker's refresh answer and a token store over fakes, for the tests of the
/// token store and of requests made with it. Every value is invented (ADR-0024).
enum TokenFixtures {
    static let now = Date(timeIntervalSince1970: 1_777_723_650) // 2026-05-02T12:07:30Z
    static let refreshKey = "POST /v1/bike-components/refresh"
    static let revokeKey = "POST /v1/bike-components/revoke"
    static let scopes = ["read", "profile:read_all", "activity:read_all"]

    static func tokens(
        access: String = "access-1",
        refresh: String = "refresh-1",
        expiresIn: TimeInterval = 6 * 3600,
        rejected: Bool = false,
    ) -> StoredTokens {
        StoredTokens(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: now.addingTimeInterval(expiresIn),
            scopes: scopes,
            rejected: rejected,
        )
    }

    /// What the store saves after `refreshedAnswer`: `/refresh` returns no scope, so the stored
    /// scopes stay.
    static let refreshedTokens = tokens(access: "access-2", refresh: "refresh-2")

    static let refreshedAnswer = FakeHTTPTransport.Answer.response(
        status: 200,
        body: Data("""
        {"access_token": "access-2", "refresh_token": "refresh-2",
        "expires_at": \(Int(now.timeIntervalSince1970) + 21600)}
        """.utf8),
    )

    static func keychain(_ tokens: StoredTokens?) throws -> FakeTokenKeychain {
        try FakeTokenKeychain(data: tokens?.encoded())
    }

    static func client(_ transport: FakeHTTPTransport) throws -> StravaClient {
        try StravaClient(
            transport: transport,
            configuration: StravaConfiguration(brokerHost: "broker.invalid"),
            now: { now },
            sleep: { _ in },
        )
    }

    static func store(_ keychain: FakeTokenKeychain, _ client: StravaClient) -> TokenStore {
        TokenStore(keychain: keychain, client: client, now: { now })
    }

    static func saved(_ keychain: FakeTokenKeychain) throws -> StoredTokens? {
        try keychain.data.map(StoredTokens.init(decoding:))
    }

    static func refreshes(_ transport: FakeHTTPTransport) -> [URLRequest] {
        transport.requests.filter { $0.url?.path() == "/v1/bike-components/refresh" }
    }
}
