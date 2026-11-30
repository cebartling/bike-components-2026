import BikeComponentsCore
import Foundation

package extension StravaActivity {
    /// An activity with plausible values; tests override only what they check.
    static func fixture(
        id: String = "1001",
        name: String = "Morning ride",
        sportType: String? = "Ride",
        isTrainer: Bool = false,
        gearID: String? = "b1000",
        start: Date = Date(timeIntervalSince1970: 1_700_000_000),
        timeZoneIdentifier: String? = "America/Chicago",
        distance: Measurement<UnitLength> = Measurement(value: 24931.4, unit: .meters),
        movingTime: Duration = .seconds(4500),
        elapsedTime: Duration = .seconds(4500),
        elevationGain: Measurement<UnitLength> = Measurement(value: 0, unit: .meters),
    ) -> StravaActivity {
        StravaActivity(
            id: id,
            name: name,
            sportType: sportType,
            isTrainer: isTrainer,
            gearID: gearID,
            start: start,
            timeZoneIdentifier: timeZoneIdentifier,
            distance: distance,
            movingTime: movingTime,
            elapsedTime: elapsedTime,
            elevationGain: elevationGain,
        )
    }
}
