import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

private let athleteKey = "GET /api/v3/athlete"
private let firstGearKey = "GET /api/v3/gear/b11111111"
private let secondGearKey = "GET /api/v3/gear/b22222222"

private func fixture(_ name: String) throws -> FakeHTTPTransport.Answer {
    try .response(status: 200, body: Fixture.data(name))
}

/// The fixtures' athlete with both bikes' gear details.
private func answers() throws -> [String: [FakeHTTPTransport.Answer]] {
    try [
        athleteKey: [fixture("athlete")],
        firstGearKey: [fixture("gear")],
        secondGearKey: [fixture("gear-without-details")],
    ]
}

/// Reads the bikes with stored tokens, in its own task, so a fake that cancels its caller
/// doesn't cancel the test's task.
private func bikes(_ transport: FakeHTTPTransport) async throws -> Result<[StravaBike], SourceError> {
    let client = try TokenFixtures.client(transport)
    let source = try StravaBikeSource(
        tokens: TokenFixtures.store(TokenFixtures.keychain(TokenFixtures.tokens()), client),
        client: client,
    )
    return await Task { () async -> Result<[StravaBike], SourceError> in
        do throws(SourceError) {
            return try await .success(source.bikes())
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

struct `Strava bike source` {
    @Test func `bikes are read from the athlete, each with its gear details`() async throws {
        let transport = try FakeHTTPTransport(answers: answers())

        let result = try await bikes(transport)

        #expect(try result.get() == [
            StravaBike(
                gearID: "b11111111",
                name: "Gravel Machine",
                brand: "Invented Cycles",
                model: "Gravelator",
                frameTypeCode: 3,
                description: "Made-up bike for tests.",
                distance: Measurement(value: 12345.6, unit: .meters),
                isPrimary: true,
            ),
            StravaBike(
                gearID: "b22222222",
                name: "Old Commuter",
                brand: nil,
                model: nil,
                frameTypeCode: nil,
                description: nil,
                distance: Measurement(value: 0, unit: .meters),
                isPrimary: false,
            ),
        ])
        #expect(sent(transport) == [
            "GET /api/v3/athlete Bearer access-1",
            "GET /api/v3/gear/b11111111 Bearer access-1",
            "GET /api/v3/gear/b22222222 Bearer access-1",
        ])
    }

    @Test func `an athlete without bikes has none, without gear requests`() async throws {
        let transport = FakeHTTPTransport(answers: [
            athleteKey: [.response(status: 200, body: Data(#"{"id": 9876543, "bikes": []}"#.utf8))],
        ])

        let result = try await bikes(transport)

        #expect(result == .success([]))
        #expect(sent(transport) == ["GET /api/v3/athlete Bearer access-1"])
    }

    @Test func `a bike whose ID isn't a gear ID is unreadableResponse, without gear requests`() async throws {
        let transport = FakeHTTPTransport(answers: [
            athleteKey: [.response(status: 200, body: Data("""
            {"bikes": [{"id": "b1/../athlete", "primary": true, "name": "Invented", "distance": 0}]}
            """.utf8))],
        ])

        let result = try await bikes(transport)

        #expect(result == .failure(.unreadableResponse(detail: "GET /athlete: AthleteResponse at bikes[0].id")))
        #expect(sent(transport) == ["GET /api/v3/athlete Bearer access-1"])
    }

    @Test func `a failed gear request fails the bikes, without requesting the rest`() async throws {
        var answers = try answers()
        answers[firstGearKey] = [.response(status: 404)]
        let transport = FakeHTTPTransport(answers: answers)

        let result = try await bikes(transport)

        #expect(result == .failure(.unavailable(detail: "GET /gear/{id}: HTTP 404")))
        #expect(sent(transport) == [
            "GET /api/v3/athlete Bearer access-1",
            "GET /api/v3/gear/b11111111 Bearer access-1",
        ])
    }

    @Test func `a task cancelled during a gear request is cancelled, without requesting the rest`() async throws {
        var answers = try answers()
        answers[firstGearKey] = try [.cancellingCaller(fixture("gear"))]
        let transport = FakeHTTPTransport(answers: answers)

        let result = try await bikes(transport)

        #expect(result == .failure(.cancelled))
        #expect(sent(transport) == [
            "GET /api/v3/athlete Bearer access-1",
            "GET /api/v3/gear/b11111111 Bearer access-1",
        ])
    }
}
