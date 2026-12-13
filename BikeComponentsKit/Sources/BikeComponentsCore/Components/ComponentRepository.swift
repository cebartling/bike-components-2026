import Foundation

/// The app's components, with their installations and service records, in the store
/// (ADR-0034). Each user action is one call and one save.
package protocol ComponentRepository: Sendable {
    /// Every stored component as Core reads it. An installation whose component or bike hasn't
    /// arrived from another device is skipped, and so is a service record whose component
    /// hasn't (ADR-0009), so a component added on another device to a bike deleted here reads
    /// as a spare (ADR-0034).
    func components() async throws(RepositoryError) -> [ComponentHistory]
    /// Stores a new component with its installations and service records: adding one is the
    /// only write that inserts a component (ADR-0034). A component whose `UUID` is stored already
    /// was added by an earlier call (a repeated tap or a retried save): the add writes nothing
    /// and returns `.added`. That is checked first, so the same call gives the same outcome on
    /// every implementation, even when a bike the first add named has been merged away since.
    /// Otherwise, when a bike one of its installations is on is gone, it adds nothing and
    /// returns `.bikeGone`.
    func add(_ history: ComponentHistory) async throws(RepositoryError) -> ComponentAddOutcome
    /// Applies `change` to the component as stored, through Core's rule method, inside the
    /// call, so a stale copy can't break a rule. A component that is gone, a target bike that
    /// is gone or a refused change writes nothing and returns that outcome, checked in that
    /// order, so the same call gives the same outcome on every implementation. Otherwise it writes
    /// the change and every installation Core read differently from the one stored, which
    /// repairs those merged from two devices, so the store reads back the history it returns.
    /// Installations waiting for their bike stay as they are.
    func change(_ id: UUID, _ change: ComponentChange, now: Date) async throws(RepositoryError)
        -> ComponentChangeOutcome
    /// Deletes the component with every installation and service record it has, in one save.
    /// A component that is already gone succeeds and deletes nothing.
    func deleteComponent(_ id: UUID) async throws(RepositoryError)
}
