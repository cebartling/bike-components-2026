import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

/// The three activities in `activities.json`, in order.
private func activities() throws -> [StravaActivity] {
    let activities = try decodeResponse([SummaryActivity].self, from: Fixture.data("activities")).map(\.activity)
    try #require(activities.count == 3)
    return activities
}

struct `Activity mapping` {
    @Test func `an activity maps every field, its start as UTC and its time zone by IANA identifier`() throws {
        let activity = try #require(try activities().first)

        #expect(activity == StravaActivity(
            id: "123456789012345",
            name: "Invented Morning Ride",
            sportType: "GravelRide",
            isTrainer: false,
            gearID: "b11111111",
            start: Date(timeIntervalSince1970: 1_777_724_109), // 2026-05-02T12:15:09Z
            timeZoneIdentifier: "America/Los_Angeles",
            distance: Measurement(value: 24680.5, unit: .meters),
            movingTime: .seconds(4321),
            elapsedTime: .seconds(4567),
            elevationGain: Measurement(value: 345.6, unit: .meters),
        ))
    }

    @Test func `a trainer ride with a null gear ID is unassigned`() throws {
        let activity = try activities()[1]

        #expect(activity.isTrainer)
        #expect(activity.gearID == nil)
        #expect(activity.sportType == "VirtualRide")
        #expect(activity.timeZoneIdentifier == "Europe/Amsterdam")
    }

    @Test func `an activity without a sport type or time zone still decodes`() throws {
        let activity = try activities()[2]

        #expect(activity.id == "55555")
        #expect(activity.sportType == nil)
        #expect(activity.timeZoneIdentifier == nil)
    }

    @Test(arguments: [
        ("(GMT-08:00) America/Los_Angeles", "America/Los_Angeles"),
        ("(GMT+05:30) Asia/Kolkata", "Asia/Kolkata"),
        ("(GMT+00:00) Not/A_Zone", nil),
        ("(GMT+01:00)", nil),
        ("Europe/Paris", nil),
        ("", nil),
    ] as [(String, String?)])
    func `the time zone is the known IANA identifier after the closing parenthesis`(
        strava: String,
        identifier: String?,
    ) {
        #expect(timeZoneIdentifier(fromStrava: strava) == identifier)
    }
}
