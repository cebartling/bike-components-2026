import Foundation

/// A bike as the app's own record (ADR-0024). Its Strava details live in the Strava cache,
/// found by its gear ID.
public struct Bike: Sendable, Equatable {
    package let id: UUID
    /// The Strava bike it is linked to, an opaque string. `nil` when unlinked (a disconnect
    /// clears it). Unique among the bikes that have one (ADR-0003, as amended by ADR-0024),
    /// which `ReconcileBikes` restores after duplicates arrive from another device (ADR-0009).
    package let gearID: String?

    /// An empty `gearID` is stored as `nil`, so an empty value never links bikes to each other.
    package init(id: UUID, gearID: String?) {
        self.id = id
        self.gearID = gearID?.isEmpty == true ? nil : gearID
    }
}
