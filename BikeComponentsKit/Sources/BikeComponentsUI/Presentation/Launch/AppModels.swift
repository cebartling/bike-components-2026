import Foundation

/// The app-wide models the composition root builds once the launch succeeds (ADR-0010).
public struct AppModels {
    /// Strava syncs, connecting and disconnecting, one at a time (ADR-0025).
    public let syncModel: SyncModel
    /// Builds the first screen's model. The Strava screen stands in for ADR-0014's root
    /// screen until #4's bike screens arrive.
    public let makeStravaModel: () -> StravaModel

    public init(syncModel: SyncModel, makeStravaModel: @escaping () -> StravaModel) {
        self.syncModel = syncModel
        self.makeStravaModel = makeStravaModel
    }
}
