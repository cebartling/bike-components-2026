import Foundation

/// Why `ComponentHistory` refused a change (ADR-0034, ADR-0011). A refused change leaves the
/// history as it was.
package enum ComponentRuleError: Error, Sendable, Equatable {
    /// A start, end, retirement or service date is later than now.
    case afterNow
    /// An installation would end at or before its start.
    case endNotAfterStart
    /// An installation would overlap another of the component's, as Core reads them. An open one
    /// runs to now, so only the latest can be open, and a zero-length one from a merge still
    /// marks where the one before it ends.
    case overlaps
    /// The component is retired, so it can't be installed, moved, removed or retired again, and
    /// none of its installations can be open.
    case retired
    /// An installation of a retired component would end after its retirement, or a spare would
    /// be retired before its last installation ended.
    case afterRetirement
    /// The component is a spare, so it can't be moved or removed: it is installed instead.
    case notInstalled
    /// The component is on a bike, so it can't be installed: it is moved instead.
    case alreadyInstalled
    /// No installation of the component has that `UUID`: it was deleted, here or on another device.
    case installationGone
    /// No service record of the component has that `UUID`: it was deleted, here or on another device.
    case serviceRecordGone
}
