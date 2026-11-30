import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Security
import Testing

private let now = TokenFixtures.now
private let refreshKey = TokenFixtures.refreshKey
private let scopes = TokenFixtures.scopes
private let refreshedTokens = TokenFixtures.refreshedTokens
private let refreshedAnswer = TokenFixtures.refreshedAnswer

private func tokens(expiresIn: TimeInterval = 6 * 3600, rejected: Bool = false) -> StoredTokens {
    TokenFixtures.tokens(expiresIn: expiresIn, rejected: rejected)
}

private func keychain(_ tokens: StoredTokens?) throws -> FakeTokenKeychain {
    try TokenFixtures.keychain(tokens)
}

private func store(_ keychain: FakeTokenKeychain, _ transport: FakeHTTPTransport) throws -> TokenStore {
    try TokenFixtures.store(keychain, TokenFixtures.client(transport))
}

private func saved(_ keychain: FakeTokenKeychain) throws -> StoredTokens? {
    try TokenFixtures.saved(keychain)
}

private func refreshes(_ transport: FakeHTTPTransport) -> [URLRequest] {
    TokenFixtures.refreshes(transport)
}

private func accessToken(_ store: TokenStore) async -> Result<String, SourceError> {
    do throws(SourceError) {
        return try await .success(store.accessToken())
    } catch {
        return .failure(error)
    }
}

struct `Token store` {
    @Test func `the item holds the tokens as one JSON value`() throws {
        let data = try tokens(rejected: true).encoded()

        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["accessToken", "refreshToken", "expiresAt", "scopes", "rejected"])
        #expect(json["expiresAt"] as? Double == now.timeIntervalSince1970 + 6 * 3600)
        #expect(json["scopes"] as? [String] == scopes)
        #expect(json["rejected"] as? Bool == true)
        #expect(try StoredTokens(decoding: data) == tokens(rejected: true))
    }

    @Test func `no item is notConnected, without a request`() async throws {
        let transport = FakeHTTPTransport(answers: [:])

        let result = try await accessToken(store(keychain(nil), transport))

        #expect(result == .failure(.notConnected))
        #expect(transport.requests.isEmpty)
    }

    @Test func `a rejected item is authorizationRejected, without a request`() async throws {
        let transport = FakeHTTPTransport(answers: [:])

        let result = try await accessToken(store(keychain(tokens(expiresIn: 60, rejected: true)), transport))

        #expect(result == .failure(.authorizationRejected))
        #expect(transport.requests.isEmpty)
    }

    @Test func `a failed read is unavailable, naming the operation and the OSStatus`() async throws {
        let keychain = try keychain(tokens())
        keychain.failReads(with: KeychainError(operation: .read, status: errSecInteractionNotAllowed))

        let result = try await accessToken(store(keychain, FakeHTTPTransport(answers: [:])))

        #expect(result == .failure(.unavailable(detail: "Keychain read: errSecInteractionNotAllowed (-25308)")))
    }

    @Test func `an item that doesn't decode is unavailable`() async throws {
        let keychain = FakeTokenKeychain(data: Data("not tokens".utf8))

        let result = try await accessToken(store(keychain, FakeHTTPTransport(answers: [:])))

        #expect(result == .failure(.unavailable(detail: "Keychain read: the item doesn't decode")))
    }

    @Test func `a token valid for more than an hour is returned as it is`() async throws {
        let transport = FakeHTTPTransport(answers: [:])

        let token = try await store(keychain(tokens(expiresIn: 3601)), transport).accessToken()

        #expect(token == "access-1")
        #expect(transport.requests.isEmpty)
    }

    @Test(arguments: [3600.0, 60, 0, -600])
    func `a token expiring within an hour is refreshed and the rotated tokens saved first`(
        expiresIn: TimeInterval,
    ) async throws {
        let keychain = try keychain(tokens(expiresIn: expiresIn))
        let transport = FakeHTTPTransport(answers: [refreshKey: [refreshedAnswer]])

        let token = try await store(keychain, transport).accessToken()

        #expect(token == "access-2")
        #expect(try saved(keychain) == refreshedTokens)
        let request = try #require(refreshes(transport).first)
        #expect(transport.requests.count == 1)
        let body = try #require(request.httpBody)
        #expect(try JSONDecoder().decode([String: String].self, from: body) == ["refresh_token": "refresh-1"])
    }

    @Test func `concurrent callers share one refresh`() async throws {
        let keychain = try keychain(tokens(expiresIn: 60))
        let transport = FakeHTTPTransport(answers: [refreshKey: [refreshedAnswer]])
        let store = try store(keychain, transport)

        async let first = accessToken(store)
        async let second = accessToken(store)
        async let third = accessToken(store)

        #expect(await [first, second, third] == Array(repeating: .success("access-2"), count: 3))
        #expect(refreshes(transport).count == 1)
    }

    @Test func `after a 401, a token that was already replaced is returned without a refresh`() async throws {
        let transport = FakeHTTPTransport(answers: [:])

        let token = try await store(keychain(tokens()), transport).tokenAfterUnauthorized("access-0")

        #expect(token == "access-1")
        #expect(transport.requests.isEmpty)
    }

    @Test func `after a 401, the stored token is refreshed even when it hasn't expired`() async throws {
        let keychain = try keychain(tokens())
        let transport = FakeHTTPTransport(answers: [refreshKey: [refreshedAnswer]])

        let token = try await store(keychain, transport).tokenAfterUnauthorized("access-1")

        #expect(token == "access-2")
        #expect(try saved(keychain) == refreshedTokens)
        #expect(refreshes(transport).count == 1)
    }

    @Test func `concurrent 401s with the same token cause one refresh`() async throws {
        let transport = FakeHTTPTransport(answers: [refreshKey: [refreshedAnswer]])
        let store = try store(keychain(tokens()), transport)

        async let first = store.tokenAfterUnauthorized("access-1")
        async let second = store.tokenAfterUnauthorized("access-1")

        #expect(try await [first, second] == ["access-2", "access-2"])
        #expect(refreshes(transport).count == 1)
    }

    @Test func `a refused refresh marks the item rejected, keeps the tokens and stops requests`() async throws {
        let keychain = try keychain(tokens(expiresIn: 60))
        let transport = FakeHTTPTransport(answers: [
            refreshKey: [.response(status: 400, body: Data(#"{"error": "provider_rejected"}"#.utf8))],
        ])
        let store = try store(keychain, transport)

        let first = await accessToken(store)
        let second = await accessToken(store)

        #expect(first == .failure(.authorizationRejected))
        #expect(second == .failure(.authorizationRejected))
        #expect(try saved(keychain) == tokens(expiresIn: 60, rejected: true))
        #expect(refreshes(transport).count == 1)
    }

    @Test(arguments: [
        (
            FakeHTTPTransport.Answer.response(status: 502, body: Data(#"{"error": "provider_unavailable"}"#.utf8)),
            SourceError.unavailable(detail: "POST /v1/bike-components/refresh: HTTP 502 provider_unavailable"),
        ),
        (.failure(URLError(.notConnectedToInternet)), .offline),
        (
            .response(status: 400, body: Data(#"{"error": "bad_request"}"#.utf8)),
            .unavailable(detail: "POST /v1/bike-components/refresh: HTTP 400 bad_request"),
        ),
    ])
    func `any other refresh failure leaves the item as it was, so the next access tries again`(
        answer: FakeHTTPTransport.Answer,
        error: SourceError,
    ) async throws {
        let keychain = try keychain(tokens(expiresIn: 60))
        let transport = FakeHTTPTransport(answers: [refreshKey: [answer, refreshedAnswer]])
        let store = try store(keychain, transport)

        let first = await accessToken(store)
        #expect(try saved(keychain) == tokens(expiresIn: 60))
        let second = await accessToken(store)

        #expect(first == .failure(error))
        #expect(second == .success("access-2"))
        #expect(refreshes(transport).count == 2)
    }

    @Test func `rejecting a token a refresh has replaced leaves the stored tokens usable`() async throws {
        let keychain = try keychain(tokens())
        let store = try store(keychain, FakeHTTPTransport(answers: [:]))

        await store.reject("access-0")

        #expect(try saved(keychain) == tokens())
        #expect(await accessToken(store) == .success("access-1"))
    }

    @Test func `a rejected mark whose write failed is kept in memory and written on a later access`() async throws {
        let keychain = try keychain(tokens(expiresIn: 60))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        let transport = FakeHTTPTransport(answers: [
            refreshKey: [.response(status: 400, body: Data(#"{"error": "provider_rejected"}"#.utf8))],
        ])
        let store = try store(keychain, transport)

        let first = await accessToken(store)
        let afterFailure = try saved(keychain)
        keychain.failWrites(with: nil)
        let second = await accessToken(store)

        #expect(first == .failure(.authorizationRejected))
        #expect(second == .failure(.authorizationRejected))
        #expect(afterFailure == tokens(expiresIn: 60))
        #expect(try saved(keychain) == tokens(expiresIn: 60, rejected: true))
        #expect(refreshes(transport).count == 1)
    }

    @Test func `rotated tokens whose write failed are kept in memory and written on a later access`() async throws {
        let keychain = try keychain(tokens(expiresIn: 60))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        let transport = FakeHTTPTransport(answers: [refreshKey: [refreshedAnswer]])
        let store = try store(keychain, transport)

        let first = try await store.accessToken()
        let afterFailure = try saved(keychain)
        let second = try await store.accessToken()
        keychain.failWrites(with: nil)
        let third = try await store.accessToken()
        let writes = keychain.writes
        let fourth = try await store.accessToken()

        #expect([first, second, third, fourth] == ["access-2", "access-2", "access-2", "access-2"])
        #expect(afterFailure == tokens(expiresIn: 60))
        #expect(try saved(keychain) == refreshedTokens)
        // One failed write after the refresh, one failed retry, one retry that succeeded; none after.
        #expect(writes == 3)
        #expect(keychain.writes == 3)
        #expect(refreshes(transport).count == 1)
    }

    @Test func `a refresh started by a cancelled caller still runs, and its tokens are saved`() async throws {
        let keychain = try keychain(tokens(expiresIn: 60))
        let transport = FakeHTTPTransport(answers: [refreshKey: [refreshedAnswer]])
        let store = try store(keychain, transport)

        let result = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await accessToken(store)
        }.value

        #expect(result == .success("access-2"))
        #expect(try saved(keychain) == refreshedTokens)
    }
}
