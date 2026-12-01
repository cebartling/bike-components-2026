import Foundation

/// A bike as the app's own record (ADR-0024). Its Strava details live in the Strava cache,
/// found by its gear ID.
public struct Bike: Sendable, Equatable {
    package let id: UUID
    /// The Strava bike it is linked to, an opaque string. `nil` when unlinked (a disconnect
    /// clears it). Unique among the bikes that have one (ADR-0003), which `ReconcileBikes`
    /// restores after duplicates arrive from another device (ADR-0009).
    package let gearID: String?

    package init(id: UUID, gearID: String?) {
        self.id = id
        self.gearID = gearID
    }
}
