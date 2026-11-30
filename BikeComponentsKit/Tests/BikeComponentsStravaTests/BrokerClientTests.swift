import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_777_723_650) // 2026-05-02T12:07:30Z
private let nextQuarterHour = Date(timeIntervalSince1970: 1_777_724_100) // 12:15:00Z

private func client(_ transport: FakeHTTPTransport, sleep: RecordingSleep) throws -> StravaClient {
    try StravaClient(
        transport: transport,
        configuration: StravaConfiguration(brokerHost: "broker.invalid"),
        now: { now },
        sleep: { try await sleep.sleep($0) },
    )
}

/// Runs a refresh in its own task, so a fake can cancel it without cancelling the test.
private func refreshInTask(_ client: StravaClient) async -> Result<TokenResponse, SourceError> {
    await Task { () async -> Result<TokenResponse, SourceError> in
        do throws(SourceError) {
            return try await .success(client.refresh(refreshToken: "invented-refresh"))
        } catch {
            return .failure(error)
        }
    }.value
}

private func json(_ text: String) -> Data {
    Data(text.utf8)
}

/// The three broker routes, called the way their callers will.
enum BrokerRoute: String, Sendable {
    case token, refresh, revoke

    var key: String {
        "POST /v1/bike-components/\(rawValue)"
    }

    func call(_ client: StravaClient) async throws(SourceError) {
        switch self {
        case .token: _ = try await client.exchange(code: "invented-code")
        case .refresh: _ = try await client.refresh(refreshToken: "invented-refresh")
        case .revoke: try await client.revoke(token: "invented-refresh")
        }
    }
}

/// One row of ADR-0025's broker table: what the broker answers a route, and the case it maps to.
struct BrokerFailure: Sendable {
    let route: BrokerRoute
    let status: Int
    let body: String
    let headers: [String: String]
    let error: SourceError

    init(_ route: BrokerRoute, _ status: Int, code: String, _ error: SourceError, headers: [String: String] = [:]) {
        self.init(route, status, body: #"{"error": "\#(code)"}"#, error, headers: headers)
    }

    init(_ route: BrokerRoute, _ status: Int, code: String, unavailable cause: String) {
        self.init(route, status, code: code, .unavailable(detail: "\(route.key): \(cause)"))
    }

    init(_ route: BrokerRoute, _ status: Int, body: String, unavailable cause: String) {
        self.init(route, status, body: body, .unavailable(detail: "\(route.key): \(cause)"), headers: [:])
    }

    /// The broker's own `429` with a `Retry-After` that isn't 1 to 86,400 whole seconds: the
    /// reset falls back to the next quarter hour.
    static func unusableRetryAfter(_ value: String) -> BrokerFailure {
        BrokerFailure(
            .refresh, 429, code: "rate_limited", .rateLimited(resetsAt: nextQuarterHour),
            headers: ["Retry-After": value],
        )
    }

    private init(_ route: BrokerRoute, _ status: Int, body: String, _ error: SourceError, headers: [String: String]) {
        self.route = route
        self.status = status
        self.body = body
        self.headers = headers
        self.error = error
    }
}

private let tokens = json("""
{"access_token": "invented-access", "refresh_token": "invented-refresh-2", "expires_at": 1777745250,
"scope": "read,profile:read_all,activity:read_all"}
""")

struct `Broker client` {
    @Test func `exchanging a code posts it as JSON to the broker and reads the tokens and scope`() async throws {
        let transport = FakeHTTPTransport(answers: [BrokerRoute.token.key: [.response(status: 200, body: tokens)]])
        let client = try client(transport, sleep: RecordingSleep(cancels: false))

        let response = try await client.exchange(code: "invented-code")

        #expect(response.accessToken == "invented-access")
        #expect(response.refreshToken == "invented-refresh-2")
        #expect(response.expiresAt == 1_777_745_250)
        #expect(response.scope == "read,profile:read_all,activity:read_all")
        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://broker.invalid/v1/bike-components/token")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
        #expect(body == ["code": "invented-code"])
    }

    @Test func `a refresh posts the refresh token, and its answer has no scope`() async throws {
        let refreshed = json(#"{"access_token": "a2", "refresh_token": "r2", "expires_at": 1777745250}"#)
        let transport = FakeHTTPTransport(answers: [BrokerRoute.refresh.key: [.response(status: 200, body: refreshed)]])
        let client = try client(transport, sleep: RecordingSleep(cancels: false))

        let response = try await client.refresh(refreshToken: "invented-refresh")

        #expect(response.accessToken == "a2")
        #expect(response.scope == nil)
        let body = try JSONDecoder().decode([String: String].self, from: #require(transport.requests.first?.httpBody))
        #expect(body == ["refresh_token": "invented-refresh"])
    }

    @Test func `a revoke posts the token and succeeds on 204`() async throws {
        let transport = FakeHTTPTransport(answers: [BrokerRoute.revoke.key: [.response(status: 204)]])
        let client = try client(transport, sleep: RecordingSleep(cancels: false))

        try await client.revoke(token: "invented-refresh")

        let request = try #require(transport.requests.first)
        #expect(request.url?.query == nil)
        let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
        #expect(body == ["token": "invented-refresh"])
    }

    /// ADR-0025's table: by the `error` code, then the status. A code the app doesn't know is
    /// never put in the detail, which holds no body.
    @Test(arguments: [
        BrokerFailure(.token, 429, code: "provider_rejected", .rateLimited(resetsAt: nextQuarterHour)),
        BrokerFailure(.refresh, 429, code: "provider_rejected", .rateLimited(resetsAt: nextQuarterHour)),
        BrokerFailure(.refresh, 400, code: "provider_rejected", .authorizationRejected),
        BrokerFailure(.refresh, 401, code: "provider_rejected", .authorizationRejected),
        BrokerFailure(.token, 400, code: "provider_rejected", .authorizationRejected),
        BrokerFailure(.revoke, 401, code: "provider_rejected", .authorizationRejected),
        BrokerFailure(
            .refresh, 429, code: "rate_limited", .rateLimited(resetsAt: now + 60), headers: ["Retry-After": "60"],
        ),
        BrokerFailure(.refresh, 429, code: "rate_limited", .rateLimited(resetsAt: nextQuarterHour)),
        .unusableRetryAfter("nan"),
        .unusableRetryAfter("inf"),
        .unusableRetryAfter("-5"),
        .unusableRetryAfter("0"),
        .unusableRetryAfter("1e3"),
        .unusableRetryAfter("86401"),
        .unusableRetryAfter("Wed, 21 Oct 2026 07:28:00 GMT"),
        BrokerFailure(.refresh, 400, code: "rate_limited", unavailable: "HTTP 400 rate_limited"),
        BrokerFailure(.refresh, 500, code: "provider_rejected", unavailable: "HTTP 500 provider_rejected"),
        BrokerFailure(.refresh, 502, code: "provider_unavailable", unavailable: "HTTP 502 provider_unavailable"),
        BrokerFailure(.refresh, 400, code: "bad_request", unavailable: "HTTP 400 bad_request"),
        BrokerFailure(.token, 404, code: "not_found", unavailable: "HTTP 404 not_found"),
        BrokerFailure(.revoke, 405, code: "method_not_allowed", unavailable: "HTTP 405 method_not_allowed"),
        BrokerFailure(.token, 413, code: "payload_too_large", unavailable: "HTTP 413 payload_too_large"),
        BrokerFailure(.refresh, 500, code: "app_not_configured", unavailable: "HTTP 500 app_not_configured"),
        BrokerFailure(.refresh, 400, code: "invented-secret-123", unavailable: "HTTP 400"),
        BrokerFailure(.refresh, 503, body: "<html>Service Unavailable</html>", unavailable: "HTTP 503"),
    ])
    func `a broker failure maps by its error code, then its status, and is never retried`(
        failure: BrokerFailure,
    ) async throws {
        let answer = FakeHTTPTransport.Answer.response(
            status: failure.status,
            body: json(failure.body),
            headers: failure.headers,
        )
        let route = failure.route
        let error = failure.error
        let transport = FakeHTTPTransport(answers: [route.key: [answer]])
        let sleep = RecordingSleep(cancels: false)
        let client = try client(transport, sleep: sleep)

        await #expect(throws: error) {
            try await route.call(client)
        }

        #expect(transport.requests.count == 1)
        #expect(sleep.durations.isEmpty)
    }

    @Test(arguments: [BrokerRoute.token, .refresh, .revoke])
    func `a network failure on a POST is not retried`(route: BrokerRoute) async throws {
        let transport = FakeHTTPTransport(answers: [route.key: [.failure(URLError(.timedOut))]])
        let sleep = RecordingSleep(cancels: false)
        let client = try client(transport, sleep: sleep)

        await #expect(throws: SourceError.unavailable(detail: "\(route.key): URLError timedOut (-1001)")) {
            try await route.call(client)
        }

        #expect(transport.requests.count == 1)
        #expect(sleep.durations.isEmpty)
    }

    @Test func `a refresh cancelled in flight is cancelled and not retried`() async throws {
        let answer = FakeHTTPTransport.Answer.cancellingCaller(.failure(URLError(.cancelled)))
        let transport = FakeHTTPTransport(answers: [BrokerRoute.refresh.key: [answer]])
        let sleep = RecordingSleep(cancels: false)

        let result = try await refreshInTask(client(transport, sleep: sleep))

        #expect(throws: SourceError.cancelled) { try result.get() }
        #expect(transport.requests.count == 1)
        #expect(sleep.durations.isEmpty)
    }

    /// A rotated refresh token that arrives after its caller was cancelled must still reach the
    /// token store, which saves it (ADR-0011).
    @Test func `tokens that arrive after the task was cancelled are still returned`() async throws {
        let transport = FakeHTTPTransport(answers: [
            BrokerRoute.refresh.key: [.cancellingCaller(.response(status: 200, body: tokens))],
        ])

        let result = try await refreshInTask(client(transport, sleep: RecordingSleep(cancels: false)))

        #expect(try result.get().refreshToken == "invented-refresh-2")
    }

    @Test func `being offline is offline`() async throws {
        let offline = FakeHTTPTransport.Answer.failure(URLError(.notConnectedToInternet))
        let transport = FakeHTTPTransport(answers: [BrokerRoute.refresh.key: [offline]])
        let client = try client(transport, sleep: RecordingSleep(cancels: false))

        await #expect(throws: SourceError.offline) {
            try await client.refresh(refreshToken: "invented-refresh")
        }
    }

    @Test func `tokens that don't decode name the route, the type and the path`() async throws {
        let incomplete = json(#"{"refresh_token": "r2", "expires_at": 1777745250}"#)
        let transport = FakeHTTPTransport(answers: [BrokerRoute.token.key: [.response(status: 200, body: incomplete)]])
        let client = try client(transport, sleep: RecordingSleep(cancels: false))

        await #expect(
            throws: SourceError.unreadableResponse(
                detail: "POST /v1/bike-components/token: TokenResponse at access_token",
            ),
        ) {
            try await client.exchange(code: "invented-code")
        }
    }
}
