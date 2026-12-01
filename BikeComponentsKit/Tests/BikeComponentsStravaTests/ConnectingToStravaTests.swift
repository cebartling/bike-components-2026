import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Security
import Testing

private let refreshKey = TokenFixtures.refreshKey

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

private let tokenKey = "POST /v1/bike-components/token"
private let grantedScopes = "read,activity:read_all,profile:read_all"

/// The broker's `/token` answer, with invented values (ADR-0024).
private let exchanged = FakeHTTPTransport.Answer.response(
    status: 200,
    body: Data("""
    {"access_token": "access-new", "refresh_token": "refresh-new",
    "expires_at": \(Int(TokenFixtures.now.timeIntervalSince1970) + 21600)}
    """.utf8),
)

/// What `connect` saves after `exchanged`, with the scopes the callback granted.
private let connectedTokens = StoredTokens(
    accessToken: "access-new",
    refreshToken: "refresh-new",
    expiresAt: TokenFixtures.now.addingTimeInterval(21600),
    scopes: ["read", "activity:read_all", "profile:read_all"],
    rejected: false,
)

/// The sign-in's callback with the given query, as the web authentication session returns it.
private func callback(_ query: [URLQueryItem]) throws -> URL {
    var components = URLComponents()
    components.scheme = "https"
    components.host = "broker.invalid"
    components.path = "/v1/bike-components/callback"
    components.queryItems = query
    return try #require(components.url)
}

/// A callback that grants every scope the app asks for, for `request`.
private func granted(_ request: AuthorizationRequest) throws -> URL {
    try callback([
        URLQueryItem(name: "state", value: request.state),
        URLQueryItem(name: "code", value: "invented-code"),
        URLQueryItem(name: "scope", value: grantedScopes),
    ])
}

/// The `state` a denied sign-in's callback carries.
enum DeniedState: CaseIterable, Sendable {
    case matching, another, absent
}

/// What a cancelled connect's callback holds: it is `cancelled` before any of it is checked.
enum CancelledCallback: CaseIterable, Sendable {
    case granted, anotherState, missingScopes
}

/// The body of each token request, in order.
private func tokenBodies(_ transport: FakeHTTPTransport) throws -> [[String: String]] {
    try transport.requests
        .filter { $0.url?.path() == "/v1/bike-components/token" }
        .map { try JSONDecoder().decode([String: String].self, from: #require($0.httpBody)) }
}

struct `Connecting to Strava` {
    @Test func `a sign-in request opens the broker's authorize route with a new random state`() async throws {
        let transport = FakeHTTPTransport(answers: [:])
        let (connection, _) = try connection(TokenFixtures.keychain(nil), transport)

        let first = await connection.authorizationRequest()
        let second = await connection.authorizationRequest()

        #expect(first.url.absoluteString == "https://broker.invalid/v1/bike-components/authorize?state=\(first.state)")
        #expect(first.callbackHost == "broker.invalid")
        #expect(first.callbackPath == "/v1/bike-components/callback")
        // 32 random bytes, base64url without padding.
        #expect(first.state.count == 43)
        #expect(first.state.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        #expect(first.state != second.state)
        #expect(transport.requests.isEmpty)
    }

    @Test func `connecting exchanges the code and saves the tokens with the granted scopes`() async throws {
        let keychain = try TokenFixtures.keychain(nil)
        let transport = FakeHTTPTransport(answers: [tokenKey: [exchanged]])
        let (connection, tokens) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()

        try await connection.connect(callback: granted(request), request: request)

        #expect(try tokenBodies(transport) == [["code": "invented-code"]])
        #expect(try TokenFixtures.saved(keychain) == connectedTokens)
        #expect(await connection.status() == .connected)
        #expect(await accessToken(tokens) == .success("access-new"))
    }

    @Test func `connecting replaces refused tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        let transport = FakeHTTPTransport(answers: [tokenKey: [exchanged]])
        let (connection, tokens) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()

        try await connection.connect(callback: granted(request), request: request)

        #expect(try TokenFixtures.saved(keychain) == connectedTokens)
        #expect(await connection.status() == .connected)
        #expect(await accessToken(tokens) == .success("access-new"))
    }

    @Test func `connecting replaces rotated tokens whose write failed`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(expiresIn: 60))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        let transport = FakeHTTPTransport(answers: [
            refreshKey: [TokenFixtures.refreshedAnswer],
            tokenKey: [exchanged],
        ])
        let (connection, tokens) = try connection(keychain, transport)
        _ = try await tokens.accessToken()
        keychain.failWrites(with: nil)
        let request = await connection.authorizationRequest()

        try await connection.connect(callback: granted(request), request: request)

        #expect(try TokenFixtures.saved(keychain) == connectedTokens)
        #expect(await accessToken(tokens) == .success("access-new"))
    }

    @Test func `an exchange answered after the caller is cancelled still saves the tokens, since the code is spent`(
    ) async throws {
        let keychain = try TokenFixtures.keychain(nil)
        let transport = FakeHTTPTransport(answers: [tokenKey: [.cancellingCaller(exchanged)]])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let url = try granted(request)

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }

        #expect(result == nil)
        #expect(try TokenFixtures.saved(keychain) == connectedTokens)
    }

    @Test(arguments: CancelledCallback.allCases)
    func `a cancelled connect is cancelled, without a request, whatever the callback holds`(
        held: CancelledCallback,
    ) async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        let transport = FakeHTTPTransport(answers: [tokenKey: [exchanged]])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let url = try callback([
            URLQueryItem(name: "state", value: held == .anotherState ? "another-state" : request.state),
            URLQueryItem(name: "code", value: "invented-code"),
            URLQueryItem(name: "scope", value: held == .missingScopes ? "read" : grantedScopes),
        ])

        let result = await failure(cancelledFirst: true) { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }

        #expect(result == .cancelled)
        #expect(transport.requests.isEmpty)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }

    @Test func `a failed Keychain write after the caller is cancelled is cancelled`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        let transport = FakeHTTPTransport(answers: [tokenKey: [.cancellingCaller(exchanged)]])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let url = try granted(request)

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }
        keychain.failWrites(with: nil)

        #expect(result == .cancelled)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }

    @Test(arguments: [
        [URLQueryItem(name: "state", value: "another-state"), URLQueryItem(name: "code", value: "invented-code")],
        [URLQueryItem(name: "code", value: "invented-code")],
        [URLQueryItem(name: "state", value: nil), URLQueryItem(name: "code", value: "invented-code")],
    ])
    func `a callback for another sign-in is invalidCallback, without a request`(query: [URLQueryItem]) async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        let transport = FakeHTTPTransport(answers: [:])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let url = try callback(query + [URLQueryItem(name: "scope", value: grantedScopes)])

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }

        #expect(result == .invalidCallback)
        #expect(transport.requests.isEmpty)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }

    @Test(arguments: [nil, ""])
    func `a callback without a code is invalidCallback, without a request`(code: String?) async throws {
        let transport = FakeHTTPTransport(answers: [:])
        let (connection, _) = try connection(TokenFixtures.keychain(nil), transport)
        let request = await connection.authorizationRequest()
        let url = try callback([
            URLQueryItem(name: "state", value: request.state),
            URLQueryItem(name: "scope", value: grantedScopes),
        ] + (code.map { [URLQueryItem(name: "code", value: $0)] } ?? []))

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }

        #expect(result == .invalidCallback)
        #expect(transport.requests.isEmpty)
    }

    /// Whatever `state` comes with it: a denial saves nothing, so it isn't an error.
    @Test(arguments: DeniedState.allCases)
    func `a sign-in the user denied is cancelled, without a request`(state: DeniedState) async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        let transport = FakeHTTPTransport(answers: [:])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let stateItem: [URLQueryItem] = switch state {
        case .matching: [URLQueryItem(name: "state", value: request.state)]
        case .another: [URLQueryItem(name: "state", value: "another-state")]
        case .absent: []
        }
        let url = try callback(stateItem + [URLQueryItem(name: "error", value: "access_denied")])

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }

        #expect(result == .cancelled)
        #expect(transport.requests.isEmpty)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }

    @Test(arguments: ["read,activity:read_all", "read,profile:read_all", "read", "", nil])
    func `scopes without profile and activity access are missingScopes, with nothing exchanged or saved`(
        scope: String?,
    ) async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        let transport = FakeHTTPTransport(answers: [:])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let url = try callback([
            URLQueryItem(name: "state", value: request.state),
            URLQueryItem(name: "code", value: "invented-code"),
        ] + (scope.map { [URLQueryItem(name: "scope", value: $0)] } ?? []))

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }

        #expect(result == .missingScopes)
        #expect(transport.requests.isEmpty)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }

    @Test func `a refused exchange is passed on and keeps the stored tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        let transport = FakeHTTPTransport(answers: [
            tokenKey: [.response(status: 400, body: Data(#"{"error": "provider_rejected"}"#.utf8))],
        ])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let url = try granted(request)

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }

        #expect(result == .authorizationRejected)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
        #expect(await connection.status() == .needsReconnect)
    }

    @Test func `a failed Keychain write is unavailable and keeps the stored tokens`() async throws {
        let keychain = try TokenFixtures.keychain(TokenFixtures.tokens(rejected: true))
        keychain.failWrites(with: KeychainError(operation: .update, status: errSecInteractionNotAllowed))
        let transport = FakeHTTPTransport(answers: [tokenKey: [exchanged]])
        let (connection, _) = try connection(keychain, transport)
        let request = await connection.authorizationRequest()
        let url = try granted(request)

        let result = await failure { () async throws(SourceError) in
            try await connection.connect(callback: url, request: request)
        }
        keychain.failWrites(with: nil)

        #expect(result == .unavailable(detail: "Keychain update: errSecInteractionNotAllowed (-25308)"))
        #expect(await connection.status() == .needsReconnect)
        #expect(try TokenFixtures.saved(keychain) == TokenFixtures.tokens(rejected: true))
    }
}
