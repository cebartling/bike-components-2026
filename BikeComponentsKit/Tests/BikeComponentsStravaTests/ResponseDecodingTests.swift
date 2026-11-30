import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

/// Which response a body is decoded as.
enum Response: Sendable {
    case activities, athlete

    func decode(_ body: String) throws(SourceError) {
        switch self {
        case .activities:
            _ = try decodeResponse([SummaryActivity].self, from: Data(body.utf8))
        case .athlete:
            _ = try decodeResponse(AthleteResponse.self, from: Data(body.utf8))
        }
    }
}

/// An activities page of one activity: every required key but `start_date` and `distance`, plus `keys`.
private func activityPage(_ keys: String) -> String {
    """
    [{"name": "Invented", "id": 1, "moving_time": 1, "elapsed_time": 1, "total_elevation_gain": 0,
    "trainer": false, \(keys)}]
    """
}

private let start = #""start_date": "2026-05-02T12:15:09Z""#

/// An athlete whose second bike has no `name`.
private let athleteWithUnnamedBike = """
{"bikes": [{"id": "b1", "primary": true, "name": "Invented", "distance": 0},
{"id": "b2", "primary": false, "distance": 0}]}
"""

struct `Response decoding` {
    /// The detail names the type and the coding path, never a value from the body.
    @Test(arguments: [
        (Response.activities, activityPage(#""distance": 1"#), "Array<SummaryActivity> at [0].start_date"),
        (.activities, activityPage(#"\#(start), "distance": "far-away""#), "Array<SummaryActivity> at [0].distance"),
        (.activities, activityPage(#"\#(start), "distance": null"#), "Array<SummaryActivity> at [0].distance"),
        (.activities, "<html>Bad gateway</html>", "Array<SummaryActivity>"),
        (.athlete, #"{"id": 1}"#, "AthleteResponse at bikes"),
        (.athlete, athleteWithUnnamedBike, "AthleteResponse at bikes[1].name"),
    ])
    func `an unreadable body names the type and the path that didn't decode`(
        response: Response,
        body: String,
        detail: String,
    ) {
        #expect(throws: SourceError.unreadableResponse(detail: detail)) {
            try response.decode(body)
        }
    }
}
