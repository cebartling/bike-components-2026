import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

private let athleteKey = "GET /api/v3/athlete"
private let refreshKey = TokenFixtures.refreshKey

private func athleteBody() throws -> FakeHTTPTransport.Answer {
    try .response(status: 200, body: Fixture.data("athlete"))
}

/// Requests `GET /athlete` with the store's tokens, in its own task, cancelled first when asked.
private func athlete(
    _ keychain: FakeTokenKeychain,
    _ transport: FakeHTTPTransport,
    cancelledFirst: Bool = false,
) async throws -> Result<AthleteResponse, SourceError> {
    let client = try TokenFixtures.client(transport)
    let store = TokenFixtures.store(keychain, client)
    return await Task { () async -> Result<AthleteResponse, SourceError> in
        if cancelledFirst {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        do throws(SourceError) {
            return try await .success(client.get(AthleteResponse.self, from: .athlete, tokens: store))
        } catch {
            return .failure(error)
        }
    }.value
}

/// Each request's method, path and bearer token, in order.
private func sent(_ transport: FakeHTTPTransport) -> [String] {
    transport.requests.map { request in
        let bearer = request.value(forHTTPHeaderField: "Authorization").map { " \($0)" } ?? ""
        return "\(request.httpMethod ?? "") \(request.url?.path() ?? "")\(bearer)"
    }
}

struct `Strava client with stored tokens` {
    @Test func `a request sends the stored access token`() async throws {
        let transport = try FakeHTTPTransport(answers: [athleteKey: [athleteBody()]])

        let result = try await athlete(TokenFixtures.keychain(TokenFixtures.tokens()), transport)

        #expect(try result.get().bikes.count == 2)
        #expect(sent(transport) == ["GET /api/v3/athlete Bearer access-1"])
    }

    @Test func `no stored tokens is notConnected, without a request`() async throws {
        let transport = FakeHTTPTransport(answers: [:])

        let result = try await athlete(TokenFixtures.keychain(nil), transport)

        #expect(result.map(\.bikes.count) == .failure(.notConnected))
        #expect(transport.requests.isEmpty)
    }

    @Test func `a 401 refreshes the token once and retries the request with the new one`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = try FakeHTTPTransport(answers: [
            athleteKey: [.response(status: 401), athleteBody()],
            refreshKey: [TokenFixtures.refreshedAnswer],
        ])

        let result = try await athlete(keychain, transport)

        #expect(try result.get().bikes.count == 2)
        #expect(sent(transport) == [
            "GET /api/v3/athlete Bearer access-1",
            "POST /v1/bike-components/refresh",
            "GET /api/v3/athlete Bearer access-2",
        ])
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.refreshedTokens)
    }

    @Test func `a 401 after the refresh and retry marks the tokens rejected`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = FakeHTTPTransport(answers: [
            athleteKey: [.response(status: 401)],
            refreshKey: [TokenFixtures.refreshedAnswer],
        ])

        let first = try await athlete(keychain, transport)
        let second = try await athlete(keychain, transport)

        #expect(first.map(\.bikes.count) == .failure(.authorizationRejected))
        #expect(second.map(\.bikes.count) == .failure(.authorizationRejected))
        var rejected = TokenFixtures.refreshedTokens
        rejected.rejected = true
        #expect(try TokenFixtures.saved(keychain) == rejected)
        #expect(sent(transport) == [
            "GET /api/v3/athlete Bearer access-1",
            "POST /v1/bike-components/refresh",
            "GET /api/v3/athlete Bearer access-2",
        ])
    }

    @Test func `a 401 whose refresh is refused is authorizationRejected, without a retry`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = FakeHTTPTransport(answers: [
            athleteKey: [.response(status: 401)],
            refreshKey: [.response(status: 400, body: Data(#"{"error": "provider_rejected"}"#.utf8))],
        ])

        let result = try await athlete(keychain, transport)

        #expect(result.map(\.bikes.count) == .failure(.authorizationRejected))
        #expect(sent(transport) == ["GET /api/v3/athlete Bearer access-1", "POST /v1/bike-components/refresh"])
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }

    @Test func `a failure other than a 401 is passed on without a refresh`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.response(status: 404)]])

        let result = try await athlete(TokenFixtures.keychain(TokenFixtures.tokens()), transport)

        #expect(result.map(\.bikes.count) == .failure(.unavailable(detail: "GET /athlete: HTTP 404")))
        #expect(sent(transport) == ["GET /api/v3/athlete Bearer access-1"])
    }

    @Test func `a cancelled caller is cancelled, but the refresh it started saves the rotated tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(expiresIn: 60))
        let transport = FakeHTTPTransport(answers: [refreshKey: [TokenFixtures.refreshedAnswer]])

        let result = try await athlete(keychain, transport, cancelledFirst: true)

        #expect(result.map(\.bikes.count) == .failure(.cancelled))
        #expect(sent(transport) == ["POST /v1/bike-components/refresh"])
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.refreshedTokens)
    }

    @Test func `a cancelled caller is cancelled whatever the token store throws`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(expiresIn: 60))
        let transport = FakeHTTPTransport(answers: [refreshKey: [.failure(URLError(.notConnectedToInternet))]])

        let failedRefresh = try await athlete(keychain, transport, cancelledFirst: true)
        let notConnected = try await athlete(TokenFixtures.keychain(nil), transport, cancelledFirst: true)

        #expect(failedRefresh.map(\.bikes.count) == .failure(.cancelled))
        #expect(notConnected.map(\.bikes.count) == .failure(.cancelled))
    }

    @Test func `a 401 answered after the caller was cancelled is cancelled, without a refresh`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = FakeHTTPTransport(answers: [
            athleteKey: [.cancellingCaller(.response(status: 401))],
            refreshKey: [TokenFixtures.refreshedAnswer],
        ])

        let result = try await athlete(keychain, transport)

        #expect(result.map(\.bikes.count) == .failure(.cancelled))
        #expect(sent(transport) == ["GET /api/v3/athlete Bearer access-1"])
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens())
    }

    @Test func `a 401 on the retry after the caller was cancelled is cancelled, rejecting nothing`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = FakeHTTPTransport(answers: [
            athleteKey: [.response(status: 401), .cancellingCaller(.response(status: 401))],
            refreshKey: [TokenFixtures.refreshedAnswer],
        ])

        let result = try await athlete(keychain, transport)

        #expect(result.map(\.bikes.count) == .failure(.cancelled))
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.refreshedTokens)
    }
}
