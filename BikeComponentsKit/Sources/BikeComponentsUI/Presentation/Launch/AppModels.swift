import Foundation

/// The app-wide models the composition root builds once the launch succeeds (ADR-0010).
public struct AppModels {
    /// Strava syncs, connecting and disconnecting, one at a time (ADR-0025).
    public let syncModel: SyncModel

    public init(syncModel: SyncModel) {
        self.syncModel = syncModel
    }
}
