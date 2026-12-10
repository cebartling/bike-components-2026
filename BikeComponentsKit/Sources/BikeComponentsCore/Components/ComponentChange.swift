import Foundation

/// One user action on a stored component, as data (ADR-0034): `ComponentRepository` applies it
/// to the component as the store holds it, inside one call, so a model's stale copy can't break
/// a rule. Each case names one of `ComponentHistory`'s rule methods.
package enum ComponentChange: Sendable, Equatable {
    /// `ComponentHistory.edit(_:)`.
    case edit(Component)
    /// `ComponentHistory.install(on:at:now:)`.
    case install(onBike: UUID, start: Date)
    /// `ComponentHistory.move(to:at:now:)`.
    case move(toBike: UUID, time: Date)
    /// `ComponentHistory.remove(at:now:)`.
    case remove(time: Date)
    /// `ComponentHistory.editInstallation(_:start:end:now:)`.
    case editInstallation(UUID, start: Date, end: Date?)
    /// `ComponentHistory.deleteInstallation(_:)`.
    case deleteInstallation(UUID)
    /// `ComponentHistory.retire(at:now:)`.
    case retire(time: Date)
    /// `ComponentHistory.addServiceRecord(at:notes:now:)`.
    case addServiceRecord(date: Date, notes: String?)
    /// `ComponentHistory.editServiceRecord(_:date:notes:now:)`.
    case editServiceRecord(UUID, date: Date, notes: String?)
    /// `ComponentHistory.deleteServiceRecord(_:)`.
    case deleteServiceRecord(UUID)

    /// The bike an install or a move puts the component on. The store must hold it, or the
    /// change writes nothing (ADR-0034).
    package var targetBikeID: UUID? {
        switch self {
        case let .install(bikeID, _), let .move(bikeID, _):
            bikeID
        case .edit, .remove, .editInstallation, .deleteInstallation, .retire, .addServiceRecord,
             .editServiceRecord, .deleteServiceRecord:
            nil
        }
    }
}

package extension ComponentHistory {
    /// Applies `change` through its rule method. A refused change throws the rule's error and
    /// leaves the history as it was.
    mutating func apply(_ change: ComponentChange, now: Date) throws(ComponentRuleError) {
        switch change {
        case let .edit(component):
            edit(component)
        case let .install(bikeID, start):
            try install(on: bikeID, at: start, now: now)
        case let .move(bikeID, time):
            try move(to: bikeID, at: time, now: now)
        case let .remove(time):
            try remove(at: time, now: now)
        case let .editInstallation(id, start, end):
            try editInstallation(id, start: start, end: end, now: now)
        case let .deleteInstallation(id):
            deleteInstallation(id)
        case let .retire(time):
            try retire(at: time, now: now)
        case let .addServiceRecord(date, notes):
            try addServiceRecord(at: date, notes: notes, now: now)
        case let .editServiceRecord(id, date, notes):
            try editServiceRecord(id, date: date, notes: notes, now: now)
        case let .deleteServiceRecord(id):
            deleteServiceRecord(id)
        }
    }
}
