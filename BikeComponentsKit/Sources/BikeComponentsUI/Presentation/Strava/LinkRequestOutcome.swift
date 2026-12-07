import BikeComponentsCore

/// How a link asked of `SyncModel` ended (ADR-0025, ADR-0030).
enum LinkRequestOutcome: Equatable {
    case linked
    /// The existing bike was deleted or merged away, so nothing was saved (ADR-0031).
    case gone
    /// The existing bike was linked since, so nothing was saved.
    case alreadyLinked
    /// The link list no longer offers the Strava bike, so nothing was saved.
    case notOffered
    /// A disconnect was waiting or running, so nothing was saved.
    case dropped
    case failed(RepositoryError)
}
