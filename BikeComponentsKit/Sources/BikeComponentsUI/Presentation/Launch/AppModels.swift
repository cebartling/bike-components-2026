import Foundation

/// The app-wide models the composition root builds once the launch succeeds (ADR-0010).
public struct AppModels {
    /// Strava syncs, connecting and disconnecting, one at a time (ADR-0025).
    public let syncModel: SyncModel
    /// Builds the root screen's model (ADR-0014), which the view showing the app owns.
    public let makeRootModel: () -> RootModel

    public init(syncModel: SyncModel, makeRootModel: @escaping () -> RootModel) {
        self.syncModel = syncModel
        self.makeRootModel = makeRootModel
    }
}
