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
    /// Stores a new bike: linking a Strava bike as a new bike is the only write that inserts one
    /// (ADR-0031). Throws `gearIDTaken` when another bike holds its gear ID (ADR-0007).
    func insert(_ bike: Bike) async throws(RepositoryError)
    /// Replaces an existing bike's gear ID and name. A bike whose `UUID` is gone is never
    /// re-created: the save inserts nothing and returns `.gone` (ADR-0031). Throws `gearIDTaken`
    /// when another bike holds its gear ID (ADR-0007).
    func save(_ bike: Bike) async throws(RepositoryError) -> BikeSaveOutcome
    /// Replaces an existing bike's name only, trimmed, an empty one stored as `nil` (ADR-0026).
    /// It writes no gear ID, so a stale copy of the bike can't undo a link, and it has no gear ID
    /// check to fail while a duplicate waits for reconciliation (ADR-0009). A bike whose `UUID`
    /// is gone is never re-created: the rename inserts nothing and returns `.gone` (ADR-0031).
    func rename(_ id: UUID, to name: String?) async throws(RepositoryError) -> BikeSaveOutcome
    /// Deletes the bike and everything that refers to it in one save (ADR-0031). A component that
    /// loses installations on it has its other installations written as Core read them, as a
    /// `ComponentRepository` change does, so a spare doesn't read as back on a bike. A bike that
    /// is already gone succeeds and deletes nothing.
    func delete(_ id: UUID) async throws(RepositoryError)
}
