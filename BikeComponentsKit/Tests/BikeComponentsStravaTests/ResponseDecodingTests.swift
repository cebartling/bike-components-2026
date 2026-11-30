import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

private func decodingActivities(_ json: String) throws(SourceError) -> [SummaryActivity] {
    try decodeResponse([SummaryActivity].self, from: Data(json.utf8))
}

/// Every required key but `start_date` and `distance`.
private let partialActivity = """
"name": "Invented", "id": 1, "moving_time": 1, "elapsed_time": 1, "total_elevation_gain": 0, "trainer": false
"""

struct `Response decoding` {
    @Test func `a missing key names the type and the path to the key`() {
        #expect(throws: SourceError.unreadableResponse(detail: "Array<SummaryActivity> at [0].start_date")) {
            try decodingActivities(#"[{\#(partialActivity), "distance": 1}]"#)
        }
    }

    @Test func `a value of the wrong type names the path, not the value`() {
        let json = #"[{\#(partialActivity), "start_date": "2026-05-02T12:15:09Z", "distance": "far-far-away"}]"#

        #expect(throws: SourceError.unreadableResponse(detail: "Array<SummaryActivity> at [0].distance")) {
            try decodingActivities(json)
        }
    }

    @Test func `a body that isn't JSON names the type alone`() {
        #expect(throws: SourceError.unreadableResponse(detail: "Array<SummaryActivity>")) {
            try decodingActivities("<html>Bad gateway</html>")
        }
    }

    @Test func `an athlete without bikes is unreadable`() {
        #expect(throws: SourceError.unreadableResponse(detail: "AthleteResponse at bikes")) {
            try decodeResponse(AthleteResponse.self, from: Data(#"{"id": 1}"#.utf8))
        }
    }
}
