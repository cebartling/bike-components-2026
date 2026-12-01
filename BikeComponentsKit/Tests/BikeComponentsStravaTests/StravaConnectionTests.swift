import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Security
import Testing

private let refreshKey = TokenFixtures.refreshKey
private let revokeKey = TokenFixtures.revokeKey
private let revoked = FakeHTTPTransport.Answer.response(status: 204)
private let deleteFailure = KeychainError(operation: .delete, status: errSecInteractionNotAllowed)

/// The connection and the token store it shares with requests, over the given fakes.
private func connection(
    _ keychain: FakeTokenKeychain,
    _ transport: FakeHTTPTransport,
) throws -> (StravaConnection, TokenStore) {
    let client = try TokenFixtures.client(transport)
    let tokens = TokenFixtures.store(keychain, client)
    return (StravaConnection(tokens: tokens, client: client), tokens)
}

/// Runs `call` in its own task, cancelled first when asked, so the test's task isn't cancelled.
/// Returns what it threw, or `nil`.
private func failure(
    cancelledFirst: Bool = false,
    _ call: @escaping @Sendable () async throws(SourceError) -> Void,
) async -> SourceError? {
    await Task { () async -> SourceError? in
        if cancelledFirst {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        do throws(SourceError) {
            try await call()
            return nil
        } catch {
            return error
        }
    }.value
}

private func accessToken(_ tokens: TokenStore) async -> Result<String, SourceError> {
    do throws(SourceError) {
        return try await .success(tokens.accessToken())
    } catch {
        return .failure(error)
    }
}

/// The body of each revoke request, in order.
private func revokeBodies(_ transport: FakeHTTPTransport) throws -> [[String: String]] {
    try transport.requests
        .filter { $0.url?.path() == "/v1/bike-components/revoke" }
        .map { try JSONDecoder().decode([String: String].self, from: #require($0.httpBody)) }
}

struct `Strava connection` {
    @Test func `revoke sends the stored refresh token to the broker and keeps the tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = FakeHTTPTransport(answers: [revokeKey: [revoked]])
        let (connection, _) = try connection(keychain, transport)

        try await connection.revoke()

        #expect(try revokeBodies(transport) == [["token": "refresh-1"]])
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens())
    }

    @Test func `revoke uses refused tokens too`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        let transport = FakeHTTPTransport(answers: [revokeKey: [revoked]])
        let (connection, _) = try connection(keychain, transport)

        try await connection.revoke()

        #expect(try revokeBodies(transport) == [["token": "refresh-1"]])
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }

    @Test func `revoke uses rotated tokens whose write failed`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(expiresIn: 60))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        let transport = FakeHTTPTransport(answers: [
            refreshKey: [TokenFixtures.refreshedAnswer],
            revokeKey: [revoked],
        ])
        let (connection, tokens) = try connection(keychain, transport)
        _ = try await tokens.accessToken()

        try await connection.revoke()

        #expect(try revokeBodies(transport) == [["token": "refresh-2"]])
    }

    @Test func `revoke without stored tokens is notConnected, without a request`() async throws {
        let transport = FakeHTTPTransport(answers: [:])
        let (connection, _) = try connection(TokenFixtures.keychain(nil), transport)

        let result = await failure { () async throws(SourceError) in try await connection.revoke() }

        #expect(result == .notConnected)
        #expect(transport.requests.isEmpty)
    }

    @Test func `a failed revoke is passed on and keeps the tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = FakeHTTPTransport(answers: [revokeKey: [.failure(URLError(.notConnectedToInternet))]])
        let (connection, _) = try connection(keychain, transport)

        let result = await failure { () async throws(SourceError) in try await connection.revoke() }

        #expect(result == .offline)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens())
    }

    @Test func `a cancelled revoke is cancelled, without a request, whatever the token store throws`() async throws {
        let transport = FakeHTTPTransport(answers: [revokeKey: [revoked]])
        let (stored, _) = try connection(TokenFixtures.keychain(TokenFixtures.tokens()), transport)
        let (missing, _) = try connection(TokenFixtures.keychain(nil), transport)

        let withTokens = await failure(cancelledFirst: true) { () async throws(SourceError) in
            try await stored.revoke()
        }
        let withoutTokens = await failure(cancelledFirst: true) { () async throws(SourceError) in
            try await missing.revoke()
        }

        #expect(withTokens == .cancelled)
        #expect(withoutTokens == .cancelled)
        #expect(transport.requests.isEmpty)
    }

    @Test func `deleting the tokens disconnects this device`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let transport = FakeHTTPTransport(answers: [:])
        let (connection, tokens) = try connection(keychain, transport)

        try await connection.deleteTokens()

        #expect(keychain.data == nil)
        #expect(await accessToken(tokens) == .failure(.notConnected))
        let revoke = await failure { () async throws(SourceError) in try await connection.revoke() }
        #expect(revoke == .notConnected)
    }

    @Test func `deleting tokens that aren't stored succeeds`() async throws {
        let (connection, _) = try connection(TokenFixtures.keychain(nil), FakeHTTPTransport(answers: [:]))

        try await connection.deleteTokens()
        try await connection.deleteTokens()
    }

    @Test func `deleting the tokens drops unsaved rotated tokens, so they aren't written back`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(expiresIn: 60))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        let transport = FakeHTTPTransport(answers: [refreshKey: [TokenFixtures.refreshedAnswer]])
        let (connection, tokens) = try connection(keychain, transport)
        _ = try await tokens.accessToken()
        keychain.failWrites(with: nil)

        try await connection.deleteTokens()

        #expect(await accessToken(tokens) == .failure(.notConnected))
        #expect(keychain.data == nil)
    }

    @Test func `a failed delete is unavailable and keeps the tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        keychain.failDeletes(with: deleteFailure)
        let (connection, tokens) = try connection(keychain, FakeHTTPTransport(answers: [:]))

        let result = await failure { () async throws(SourceError) in try await connection.deleteTokens() }

        #expect(result == .unavailable(detail: "Keychain delete: errSecInteractionNotAllowed (-25308)"))
        #expect(await accessToken(tokens) == .success("access-1"))
    }

    @Test func `a failed delete keeps unsaved rotated tokens, so a retried disconnect revokes them`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(expiresIn: 60))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        keychain.failDeletes(with: deleteFailure)
        let transport = FakeHTTPTransport(answers: [
            refreshKey: [TokenFixtures.refreshedAnswer],
            revokeKey: [revoked],
        ])
        let (connection, tokens) = try connection(keychain, transport)
        _ = try await tokens.accessToken()

        let result = await failure { () async throws(SourceError) in try await connection.deleteTokens() }
        try await connection.revoke()

        #expect(result == .unavailable(detail: "Keychain delete: errSecInteractionNotAllowed (-25308)"))
        #expect(try revokeBodies(transport) == [["token": "refresh-2"]])
    }

    @Test func `a cancelled delete is cancelled and keeps the tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        let (connection, _) = try connection(keychain, FakeHTTPTransport(answers: [:]))

        let result = await failure(cancelledFirst: true) { () async throws(SourceError) in
            try await connection.deleteTokens()
        }

        #expect(result == .cancelled)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens())
    }

    @Test func `stored tokens are connected, refused ones need a reconnect, none aren't connected`() async throws {
        let transport = FakeHTTPTransport(answers: [:])
        let (stored, _) = try connection(TokenFixtures.keychain(TokenFixtures.tokens()), transport)
        let (refused, _) = try connection(TokenFixtures.keychain(TokenFixtures.tokens(rejected: true)), transport)
        let (missing, _) = try connection(TokenFixtures.keychain(nil), transport)

        #expect(await stored.status() == .connected)
        #expect(await refused.status() == .needsReconnect)
        #expect(await missing.status() == .notConnected)
        #expect(transport.requests.isEmpty)
    }

    @Test func `tokens the Keychain can't read count as connected, so the next request reports why`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens())
        keychain.failReads(with: KeychainError(operation: .read, status: errSecInteractionNotAllowed))
        let (connection, _) = try connection(keychain, FakeHTTPTransport(answers: [:]))

        #expect(await connection.status() == .connected)
    }

    @Test func `deleted tokens aren't connected`() async throws {
        let (connection, _) = try connection(
            TokenFixtures.keychain(TokenFixtures.tokens()),
            FakeHTTPTransport(answers: [:]),
        )

        try await connection.deleteTokens()

        #expect(await connection.status() == .notConnected)
    }
}
