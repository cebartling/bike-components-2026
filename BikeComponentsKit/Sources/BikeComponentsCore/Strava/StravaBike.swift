import Foundation

/// One of the athlete's bikes as Strava returns it (ADR-0025).
public struct StravaBike: Sendable, Equatable {
    /// Strava's gear ID, an opaque string.
    package let gearID: String
    package let name: String
    package let brand: String?
    package let model: String?
    /// Strava's `frame_type` integer; #4 decides its words.
    package let frameTypeCode: Int?
    package let description: String?
    /// The distance Strava has recorded on the bike.
    package let distance: Measurement<UnitLength>
    package let isPrimary: Bool

    package init(
        gearID: String,
        name: String,
        brand: String?,
        model: String?,
        frameTypeCode: Int?,
        description: String?,
        distance: Measurement<UnitLength>,
        isPrimary: Bool,
    ) {
        self.gearID = gearID
        self.name = name
        self.brand = brand
        self.model = model
        self.frameTypeCode = frameTypeCode
        self.description = description
        self.distance = distance
        self.isPrimary = isPrimary
    }
}
