import Foundation

/// One activity Strava returned, of any sport type (ADR-0025).
///
/// `RideSource` hands these over unfiltered; `isRide` decides which ones the app keeps.
package struct StravaActivity: Sendable, Equatable {
    /// Strava's activity ID, kept as an opaque string like gear IDs.
    package let id: String
    package let name: String
    /// Strava's `sport_type`. Open-ended, so a `String` (ADR-0011); `nil` when Strava omits it.
    package let sportType: String?
    package let isTrainer: Bool
    /// The bike's Strava gear ID. `nil` for a ride with no bike, which is shown as unassigned.
    package let gearID: String?
    package let start: Date
    /// The IANA identifier read from Strava's `timezone`, when it names a known time zone.
    package let timeZoneIdentifier: String?
    package let distance: Measurement<UnitLength>
    package let movingTime: Duration
    package let elapsedTime: Duration
    package let elevationGain: Measurement<UnitLength>

    package init(
        id: String,
        name: String,
        sportType: String?,
        isTrainer: Bool,
        gearID: String?,
        start: Date,
        timeZoneIdentifier: String?,
        distance: Measurement<UnitLength>,
        movingTime: Duration,
        elapsedTime: Duration,
        elevationGain: Measurement<UnitLength>,
    ) {
        self.id = id
        self.name = name
        self.sportType = sportType
        self.isTrainer = isTrainer
        self.gearID = gearID
        self.start = start
        self.timeZoneIdentifier = timeZoneIdentifier
        self.distance = distance
        self.movingTime = movingTime
        self.elapsedTime = elapsedTime
        self.elevationGain = elevationGain
    }

    /// Whether the app keeps this activity: its sport type is one of the cycling types (#3).
    /// An activity with no sport type, or a type Strava adds later, is not a ride.
    package var isRide: Bool {
        guard let sportType else { return false }
        return Self.cyclingSportTypes.contains(sportType)
    }

    private static let cyclingSportTypes: Set<String> = [
        "Ride", "MountainBikeRide", "GravelRide", "EBikeRide",
        "EMountainBikeRide", "VirtualRide", "Velomobile", "Handcycle",
    ]
}
