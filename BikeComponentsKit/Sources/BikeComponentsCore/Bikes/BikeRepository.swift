import Foundation

/// The app's bikes in the store (ADR-0003, ADR-0007).
public protocol BikeRepository: Sendable {
    /// Every bike in the store.
    func bikes() async throws(RepositoryError) -> [Bike]
    /// Applies every merge in one call and one save, so the store is never left half-merged
    /// (ADR-0009): moves each loser's app-owned data to its winner, then deletes the losers.
    /// The winners' fields stay as they are.
    ///
    /// Another device's changes can arrive after `bikes()`, so a merge whose winner is gone is
    /// skipped whole (its losers stay for the next reconciliation), and a loser that is gone is
    /// ignored.
    func merge(_ merges: [BikeMerge]) async throws(RepositoryError)
    /// Clears every bike's gear ID in one save, keeping the bikes and their app-owned data: a
    /// disconnect unlinks every bike on every device (ADR-0024).
    func unlinkAll() async throws(RepositoryError)
}
