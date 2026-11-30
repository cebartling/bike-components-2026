@testable import BikeComponentsStrava
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_777_723_650) // 2026-05-02T12:07:30Z
private let nextQuarterHour = Date(timeIntervalSince1970: 1_777_724_100) // 12:15:00Z
private let nextMidnight = Date(timeIntervalSince1970: 1_777_766_400) // 2026-05-03T00:00:00Z

private func response(_ headers: [String: String]) throws -> HTTPURLResponse {
    let url = try #require(URL(string: "https://www.strava.com/api/v3/athlete"))
    return try #require(HTTPURLResponse(url: url, statusCode: 429, httpVersion: "HTTP/1.1", headerFields: headers))
}

struct `Rate limit reset` {
    @Test(arguments: [
        ([:], nextQuarterHour),
        (["X-RateLimit-Limit": "200,2000", "X-RateLimit-Usage": "201,1500"], nextQuarterHour),
        (["X-RateLimit-Limit": "200,2000", "X-RateLimit-Usage": "150,2000"], nextMidnight),
        (["X-ReadRateLimit-Limit": "100, 1000", "X-ReadRateLimit-Usage": "40, 1001"], nextMidnight),
        (["X-RateLimit-Limit": "200,2000", "X-RateLimit-Usage": "lots"], nextQuarterHour),
        (["X-RateLimit-Usage": "150,2000"], nextQuarterHour),
    ] as [([String: String], Date)])
    func `a daily usage at its limit resets at midnight UTC, anything else at the next quarter hour`(
        headers: [String: String],
        reset: Date,
    ) throws {
        #expect(try rateLimitReset(of: response(headers), now: now) == reset)
    }

    @Test func `at a quarter hour exactly, the reset is the next one`() throws {
        let quarterHour = Date(timeIntervalSince1970: 1_777_724_100) // 12:15:00Z

        let reset = try rateLimitReset(of: response([:]), now: quarterHour)

        #expect(reset == Date(timeIntervalSince1970: 1_777_725_000)) // 12:30:00Z
    }
}
