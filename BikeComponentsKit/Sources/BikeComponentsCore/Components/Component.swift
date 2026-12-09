import Foundation

/// A part the user tracks: on a bike, a spare, or retired (ADR-0034). Which bike it is on
/// comes from its installations, held with it by `ComponentHistory`.
package struct Component: Sendable, Equatable {
    package let id: UUID
    package let kind: ComponentKind
    package let name: String?
    package let brand: String?
    package let model: String?
    package let notes: String?
    /// Shown as a date. No rule reads it.
    package let purchased: Date?
    /// When it was retired, if it was. Set by `ComponentHistory.retire(at:now:)`.
    package internal(set) var retired: Date?
    /// `nil` when it isn't tracked.
    package let interval: ServiceInterval?

    /// The text fields are trimmed at their ends, and an empty one is stored as `nil` (ADR-0034).
    package init(
        id: UUID,
        kind: ComponentKind,
        name: String?,
        brand: String?,
        model: String?,
        notes: String?,
        purchased: Date?,
        retired: Date?,
        interval: ServiceInterval?,
    ) {
        self.id = id
        self.kind = kind
        self.name = typedText(name)
        self.brand = typedText(brand)
        self.model = typedText(model)
        self.notes = typedText(notes)
        self.purchased = purchased
        self.retired = retired
        self.interval = interval
    }
}
