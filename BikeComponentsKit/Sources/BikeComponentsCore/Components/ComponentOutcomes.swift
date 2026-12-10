import Foundation

/// What adding a component did (ADR-0034). A bike that is gone isn't a failure: it was deleted,
/// on this device or another, or merged away, and nothing is added.
package enum ComponentAddOutcome: Sendable, Equatable {
    case added
    /// A bike one of its installations is on is gone, so nothing was added.
    case bikeGone
}

/// What a change to a stored component did (ADR-0034). Like `BikeSaveOutcome`, a record that is
/// gone isn't a failure, and neither is a refusal: nothing was written.
package enum ComponentChangeOutcome: Sendable, Equatable {
    /// The component as the store now reads it.
    case changed(ComponentHistory)
    /// Core's rule refused the change.
    case refused(ComponentRuleError)
    /// No component has that `UUID`: it was deleted, here or on another device.
    case componentGone
    /// The bike an install or a move would put the component on is gone.
    case bikeGone
}
