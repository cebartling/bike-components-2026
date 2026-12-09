import Foundation

/// A service done on a component (ADR-0034). The latest restarts the component's interval. It
/// belongs to the component, not to a bike.
package struct ServiceRecord: Sendable, Equatable {
    package let id: UUID
    package let componentID: UUID
    package let date: Date
    package let notes: String?

    /// `notes` are trimmed at their ends, and empty ones are stored as `nil` (ADR-0034).
    package init(id: UUID, componentID: UUID, date: Date, notes: String?) {
        self.id = id
        self.componentID = componentID
        self.date = date
        self.notes = typedText(notes)
    }
}
