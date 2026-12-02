import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

private let athleteKey = "GET /api/v3/athlete"
private let activitiesKey = "GET /api/v3/athlete/activities?per_page=200"

/// The fixtures' athlete, both bikes' gear details and an empty page of activities.
private func dataAnswers() throws -> [String: [FakeHTTPTransport.Answer]] {
    try [
        athleteKey: [.response(status: 200, body: Fixture.data("athlete"))],
        "GET /api/v3/gear/b11111111": [.response(status: 200, body: Fixture.data("gear"))],
        "GET /api/v3/gear/b22222222": [.response(status: 200, body: Fixture.data("gear-without-details"))],
        activitiesKey: [.response(status: 200, body: Data("[]".utf8))],
    ]
}

private func adapter(_ keychain: FakeTokenKeychain, _ transport: FakeHTTPTransport) throws -> StravaAdapter {
    try StravaAdapter(
        keychain: keychain,
        configuration: StravaConfiguration(brokerHost: "broker.invalid"),
        transport: transport,
        now: { TokenFixtures.now },
        sleep: { _ in },
    )
}

/// The bearer token of each request to Strava's API, in order.
private func bearers(_ transport: FakeHTTPTransport) -> [String] {
    transport.requests
        .filter { $0.url?.path().hasPrefix("/api/v3/") == true }
        .compactMap { $0.value(forHTTPHeaderField: "Authorization") }
}

struct `Strava adapter` {
    @Test func `the connection, bikes and rides read the same stored tokens`() async throws {
        let transport = try FakeHTTPTransport(answers: dataAnswers())
        let adapter = try adapter(TokenFixtures.keychain(TokenFixtures.tokens()), transport)

        let status = await adapter.connection.status()
        _ = try await adapter.bikes.bikes()
        _ = try await adapter.rides.activities(before: nil, pageSize: 200)

        #expect(status == .connected)
        #expect(bearers(transport) == Array(repeating: "Bearer access-1", count: 4))
    }

    @Test func `tokens one port refreshed serve the others, even when the Keychain didn't save them`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(expiresIn: 60))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        var answers = try dataAnswers()
        answers[TokenFixtures.refreshKey] = [TokenFixtures.refreshedAnswer]
        answers[TokenFixtures.revokeKey] = [.response(status: 204)]
        let transport = FakeHTTPTransport(answers: answers)
        let adapter = try adapter(keychain, transport)

        _ = try await adapter.rides.activities(before: nil, pageSize: 200)
        _ = try await adapter.bikes.bikes()
        try await adapter.connection.revoke()

        #expect(TokenFixtures.refreshes(transport).count == 1)
        #expect(bearers(transport) == Array(repeating: "Bearer access-2", count: 4))
        let revoke = try #require(transport.requests.last { $0.url?.path() == "/v1/bike-components/revoke" })
        let body = try JSONDecoder().decode([String: String].self, from: #require(revoke.httpBody))
        #expect(body == ["token": "refresh-2"])
    }
}
