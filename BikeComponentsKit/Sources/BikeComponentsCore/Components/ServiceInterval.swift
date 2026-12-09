import Foundation

/// When a component is due for service (ADR-0034): after a distance, a ride time or a number of
/// calendar months since the interval's start, whichever comes first. At least one measure.
package struct ServiceInterval: Sendable, Equatable {
    /// Kept in the unit typed, so a distance never drifts by conversion (ADR-0018).
    package let distance: Measurement<UnitLength>?
    package let rideTime: Duration?
    package let months: Int?

    /// `nil` without a measure, with a measure of zero or less, or with a distance that isn't a
    /// finite number. A field left empty is no measure.
    package init?(distance: Measurement<UnitLength>?, rideTime: Duration?, months: Int?) {
        guard distance != nil || rideTime != nil || months != nil else { return nil }
        if let distance, distance.value <= 0 || !distance.value.isFinite {
            return nil
        }
        if let rideTime, rideTime <= .zero {
            return nil
        }
        if let months, months <= 0 {
            return nil
        }
        self.distance = distance
        self.rideTime = rideTime
        self.months = months
    }
}
