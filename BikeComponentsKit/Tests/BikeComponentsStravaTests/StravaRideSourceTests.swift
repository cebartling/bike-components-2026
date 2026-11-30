import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

/// One second after the newest start in `activities.json`, as Core's cursor would be.
private let before = Date(timeIntervalSince1970: 1_777_724_110) // 2026-05-02T12:15:10Z

/// Reads one page with stored tokens.
private func activities(
    _ transport: FakeHTTPTransport,
    before: Date?,
    pageSize: Int,
) async throws -> Result<[StravaActivity], SourceError> {
    let client = try TokenFixtures.client(transport)
    let source = try StravaRideSource(
        tokens: TokenFixtures.store(TokenFixtures.keychain(TokenFixtures.tokens()), client),
        client: client,
    )
    do throws(SourceError) {
        return try await .success(source.activities(before: before, pageSize: pageSize))
    } catch {
        return .failure(error)
    }
}

struct `Strava ride source` {
    @Test func `a page is requested before its cursor, and every activity on it is mapped`() async throws {
        let transport = try FakeHTTPTransport(answers: [
            "GET /api/v3/athlete/activities?before=1777724110&per_page=200": [
                .response(status: 200, body: Fixture.data("activities")),
            ],
        ])

        let result = try await activities(transport, before: before, pageSize: 200)

        let page = try result.get()
        #expect(page.map(\.id) == ["123456789012345", "98765", "55555"])
        #expect(page.map(\.sportType) == ["GravelRide", "VirtualRide", nil])
        #expect(transport.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer access-1"])
    }

    @Test func `the first page is requested without a cursor`() async throws {
        let transport = FakeHTTPTransport(answers: [
            "GET /api/v3/athlete/activities?per_page=50": [.response(status: 200, body: Data("[]".utf8))],
        ])

        let result = try await activities(transport, before: nil, pageSize: 50)

        #expect(result == .success([]))
        #expect(transport.requests.count == 1)
    }

    @Test func `a page that doesn't decode is unreadableResponse naming the endpoint and the path`() async throws {
        let transport = FakeHTTPTransport(answers: [
            "GET /api/v3/athlete/activities?per_page=200": [
                .response(status: 200, body: Data(#"[{"id": 1, "name": "Invented"}]"#.utf8)),
            ],
        ])

        let result = try await activities(transport, before: nil, pageSize: 200)

        #expect(result == .failure(.unreadableResponse(
            detail: "GET /athlete/activities: Array<SummaryActivity> at [0].trainer",
        )))
    }
}
