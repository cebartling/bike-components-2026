import BikeComponentsCore

/// How a connect asked of `SyncModel` ended (ADR-0025).
enum ConnectOutcome: Equatable {
    /// The tokens are saved, and a sync is on its way.
    case connected
    /// A disconnect was waiting or running, so nothing was exchanged.
    case dropped
    case failed(SourceError)
}
