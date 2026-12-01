import Foundation

/// The app's bikes in the store (ADR-0003, ADR-0007).
public protocol BikeRepository: Sendable {
    /// Every bike in the store.
    func bikes() async throws(RepositoryError) -> [Bike]
    /// Applies every merge in one call and one save, so the store is never left half-merged
    /// (ADR-0009): moves each loser's app-owned data to its winner, then deletes the losers.
    /// The winners' fields stay as they are.
    func merge(_ merges: [BikeMerge]) async throws(RepositoryError)
}
