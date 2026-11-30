import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_777_723_650) // 2026-05-02T12:07:30Z
private let athleteKey = "GET /api/v3/athlete"

private func client(_ transport: FakeHTTPTransport, sleep: RecordingSleep) throws -> StravaClient {
    try StravaClient(
        transport: transport,
        configuration: StravaConfiguration(brokerHost: "broker.invalid"),
        now: { now },
        sleep: { try await sleep.sleep($0) },
    )
}

private func athlete(
    _ transport: FakeHTTPTransport,
    sleep: RecordingSleep = RecordingSleep(cancels: false),
) async throws -> AthleteResponse {
    try await client(transport, sleep: sleep).get(AthleteResponse.self, from: .athlete, token: "token-1")
}

/// Runs the request in its own task, so a fake can cancel it without cancelling the test.
private func athleteInTask(
    _ transport: FakeHTTPTransport,
    sleep: RecordingSleep = RecordingSleep(cancels: false),
    cancelledFirst: Bool = false,
) async throws -> Result<AthleteResponse, SourceError> {
    let client = try client(transport, sleep: sleep)
    return await Task { () async -> Result<AthleteResponse, SourceError> in
        if cancelledFirst {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        do throws(SourceError) {
            return try await .success(client.get(AthleteResponse.self, from: .athlete, token: "token-1"))
        } catch {
            return .failure(error)
        }
    }.value
}

private func athleteBody() throws -> FakeHTTPTransport.Answer {
    try .response(status: 200, body: Fixture.data("athlete"))
}

struct `Strava client` {
    @Test func `a GET sends the bearer token to the API and decodes the answer`() async throws {
        let transport = try FakeHTTPTransport(answers: [athleteKey: [athleteBody()]])

        let athlete = try await athlete(transport)

        #expect(athlete.bikes.count == 2)
        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://www.strava.com/api/v3/athlete")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer token-1")
    }

    @Test(arguments: [
        (StravaEndpoint.athlete, "https://www.strava.com/api/v3/athlete", "GET /athlete"),
        (.gear(id: "b11111111"), "https://www.strava.com/api/v3/gear/b11111111", "GET /gear/{id}"),
        (
            .activities(before: now, perPage: 200),
            "https://www.strava.com/api/v3/athlete/activities?before=1777723650&per_page=200",
            "GET /athlete/activities",
        ),
        (
            .activities(before: nil, perPage: 30),
            "https://www.strava.com/api/v3/athlete/activities?per_page=30",
            "GET /athlete/activities",
        ),
    ])
    func `an endpoint builds its URL and names its template`(
        endpoint: StravaEndpoint,
        url: String,
        template: String,
    ) {
        #expect(endpoint.url?.absoluteString == url)
        #expect(endpoint.template == template)
    }

    @Test(arguments: ["", "../athlete", "b1/2", "b1?x=1", "b 1", "bé1"])
    func `a gear ID that isn't letters and digits builds no request`(id: String) async throws {
        let transport = FakeHTTPTransport(answers: [:])
        let client = try client(transport, sleep: RecordingSleep(cancels: false))

        #expect(StravaEndpoint.gear(id: id).url == nil)
        await #expect(throws: SourceError.unavailable(detail: "GET /gear/{id}: invalid URL")) {
            try await client.get(DetailedGear.self, from: .gear(id: id), token: "token-1")
        }
        #expect(transport.requests.isEmpty)
    }

    @Test(arguments: [
        (StravaEndpoint.gear(id: "b11111111"), "GET /api/v3/gear/b11111111", "GET /gear/{id}: HTTP 404"),
        (
            .activities(before: now, perPage: 200),
            "GET /api/v3/athlete/activities?before=1777723650&per_page=200",
            "GET /athlete/activities: HTTP 404",
        ),
    ])
    func `a failure's detail names the template, never the ID or query`(
        endpoint: StravaEndpoint,
        key: String,
        detail: String,
    ) async throws {
        let transport = FakeHTTPTransport(answers: [key: [.response(status: 404)]])
        let client = try client(transport, sleep: RecordingSleep(cancels: false))

        await #expect(throws: SourceError.unavailable(detail: detail)) {
            try await client.get(AthleteResponse.self, from: endpoint, token: "token-1")
        }
    }

    @Test(arguments: [
        (401, SourceError.authorizationRejected),
        (400, .unavailable(detail: "GET /athlete: HTTP 400")),
        (403, .unavailable(detail: "GET /athlete: HTTP 403")),
        (404, .unavailable(detail: "GET /athlete: HTTP 404")),
        (501, .unavailable(detail: "GET /athlete: HTTP 501")),
        (429, .rateLimited(resetsAt: Date(timeIntervalSince1970: 1_777_724_100))),
    ])
    func `a status that isn't retried maps to its case after one request`(
        status: Int,
        error: SourceError,
    ) async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.response(status: status)]])
        let sleep = RecordingSleep(cancels: false)

        await #expect(throws: error) {
            try await athlete(transport, sleep: sleep)
        }

        #expect(transport.requests.count == 1)
        #expect(sleep.durations.isEmpty)
    }

    @Test(arguments: [500, 502, 503, 504])
    func `a server error is retried twice, after 1 and 2 seconds, then reported`(status: Int) async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.response(status: status)]])
        let sleep = RecordingSleep(cancels: false)

        await #expect(throws: SourceError.unavailable(detail: "GET /athlete: HTTP \(status)")) {
            try await athlete(transport, sleep: sleep)
        }

        #expect(transport.requests.count == 3)
        #expect(sleep.durations == [.seconds(1), .seconds(2)])
    }

    @Test func `a retry that succeeds returns the answer`() async throws {
        let transport = try FakeHTTPTransport(answers: [athleteKey: [.response(status: 503), athleteBody()]])
        let sleep = RecordingSleep(cancels: false)

        let athlete = try await athlete(transport, sleep: sleep)

        #expect(athlete.bikes.count == 2)
        #expect(transport.requests.count == 2)
        #expect(sleep.durations == [.seconds(1)])
    }

    @Test func `a transient network error is retried twice, then reported by code name and number`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.failure(URLError(.timedOut))]])
        let sleep = RecordingSleep(cancels: false)

        await #expect(throws: SourceError.unavailable(detail: "GET /athlete: URLError timedOut (-1001)")) {
            try await athlete(transport, sleep: sleep)
        }

        #expect(transport.requests.count == 3)
        #expect(sleep.durations == [.seconds(1), .seconds(2)])
    }

    @Test(arguments: [URLError.Code.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff])
    func `being offline is reported at once`(code: URLError.Code) async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.failure(URLError(code))]])

        await #expect(throws: SourceError.offline) {
            try await athlete(transport)
        }

        #expect(transport.requests.count == 1)
    }

    @Test func `a cancelled URL error while the task isn't cancelled is unavailable and not retried`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.failure(URLError(.cancelled))]])

        await #expect(throws: SourceError.unavailable(detail: "GET /athlete: URLError cancelled (-999)")) {
            try await athlete(transport)
        }

        #expect(transport.requests.count == 1)
    }

    @Test func `a body that doesn't decode names the endpoint and is not retried`() async throws {
        let noBikes = Data(#"{"id": 1}"#.utf8)
        let transport = FakeHTTPTransport(answers: [athleteKey: [.response(status: 200, body: noBikes)]])

        await #expect(throws: SourceError.unreadableResponse(detail: "GET /athlete: AthleteResponse at bikes")) {
            try await athlete(transport)
        }

        #expect(transport.requests.count == 1)
    }

    @Test func `a request cancelled in flight is cancelled, not a network error`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.cancellingCaller(.failure(URLError(.cancelled)))]])

        let result = try await athleteInTask(transport)

        #expect(throws: SourceError.cancelled) { try result.get() }
        #expect(transport.requests.count == 1)
    }

    @Test func `a task cancelled before a retry neither waits nor sends a further request`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.cancellingCaller(.response(status: 503))]])
        let sleep = RecordingSleep(cancels: false)

        let result = try await athleteInTask(transport, sleep: sleep)

        #expect(throws: SourceError.cancelled) { try result.get() }
        #expect(transport.requests.count == 1)
        #expect(sleep.durations.isEmpty)
    }

    @Test func `a retry wait that is cancelled is cancelled`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.response(status: 503)]])
        let sleep = RecordingSleep(cancels: true)

        await #expect(throws: SourceError.cancelled) {
            try await athlete(transport, sleep: sleep)
        }

        #expect(transport.requests.count == 1)
        #expect(sleep.durations == [.seconds(1)])
    }

    @Test func `an error that isn't a URL error is unavailable, named by its type, and not retried`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.failure(TransportBug())]])

        await #expect(throws: SourceError.unavailable(detail: "GET /athlete: TransportBug")) {
            try await athlete(transport)
        }

        #expect(transport.requests.count == 1)
    }

    @Test func `a URL error code without a name is reported by its number after its retries`() async throws {
        let transport = FakeHTTPTransport(answers: [athleteKey: [.failure(URLError(.badURL))]])

        await #expect(throws: SourceError.unavailable(detail: "GET /athlete: URLError code (-1000)")) {
            try await athlete(transport)
        }

        #expect(transport.requests.count == 3)
    }

    @Test func `a task cancelled before the first attempt sends nothing`() async throws {
        let transport = try FakeHTTPTransport(answers: [athleteKey: [athleteBody()]])

        let result = try await athleteInTask(transport, cancelledFirst: true)

        #expect(throws: SourceError.cancelled) { try result.get() }
        #expect(transport.requests.isEmpty)
    }
}

/// An error a transport could throw that isn't a `URLError`.
private struct TransportBug: Error {}
