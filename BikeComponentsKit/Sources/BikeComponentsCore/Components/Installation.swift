import Foundation

/// A window of time a component spent on a bike (ADR-0034). Both ends are instants. An
/// installation with no end is open: the component is still on that bike.
package struct Installation: Sendable, Equatable {
    package let id: UUID
    package let componentID: UUID
    package let bikeID: UUID
    package internal(set) var start: Date
    package internal(set) var end: Date?

    package init(id: UUID, componentID: UUID, bikeID: UUID, start: Date, end: Date?) {
        self.id = id
        self.componentID = componentID
        self.bikeID = bikeID
        self.start = start
        self.end = end
    }
}
