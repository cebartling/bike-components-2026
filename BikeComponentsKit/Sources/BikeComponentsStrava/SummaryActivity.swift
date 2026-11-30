import BikeComponentsCore
import Foundation

/// One activity in `GET /athlete/activities`. `start_date_local` isn't decoded: its `Z` is
/// wrong (ADR-0011).
struct SummaryActivity: Decodable {
    let id: Int64
    let name: String
    /// Optional, so an activity without one is skipped as not a ride instead of failing its page.
    let sportType: String?
    let trainer: Bool
    let gearID: String?
    let startDate: Date
    /// Like `(GMT-08:00) America/Los_Angeles`.
    let timezone: String?
    /// Meters.
    let distance: Double
    /// Seconds.
    let movingTime: Int
    /// Seconds.
    let elapsedTime: Int
    /// Meters.
    let totalElevationGain: Double

    enum CodingKeys: String, CodingKey {
        case id, name, trainer, timezone, distance
        case sportType = "sport_type"
        case gearID = "gear_id"
        case startDate = "start_date"
        case movingTime = "moving_time"
        case elapsedTime = "elapsed_time"
        case totalElevationGain = "total_elevation_gain"
    }

    var activity: StravaActivity {
        StravaActivity(
            id: String(id),
            name: name,
            sportType: sportType,
            isTrainer: trainer,
            gearID: gearID,
            start: startDate,
            timeZoneIdentifier: timezone.flatMap(timeZoneIdentifier(fromStrava:)),
            distance: Measurement(value: distance, unit: .meters),
            movingTime: .seconds(movingTime),
            elapsedTime: .seconds(elapsedTime),
            elevationGain: Measurement(value: totalElevationGain, unit: .meters),
        )
    }
}

/// The IANA identifier after the closing parenthesis of Strava's `timezone`, when it names a
/// time zone this device knows (ADR-0025).
func timeZoneIdentifier(fromStrava timezone: String) -> String? {
    guard let parenthesis = timezone.lastIndex(of: ")") else { return nil }
    let identifier = timezone[timezone.index(after: parenthesis)...].trimmingCharacters(in: .whitespaces)
    return TimeZone(identifier: identifier) == nil ? nil : identifier
}
