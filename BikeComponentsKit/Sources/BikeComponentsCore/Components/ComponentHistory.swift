import Foundation

/// A component with its installations and service records (ADR-0034).
package struct ComponentHistory: Sendable, Equatable {
    package private(set) var component: Component
    /// As Core reads them (`reading(_:retired:)`), in start order.
    package private(set) var installations: [Installation]
    package private(set) var serviceRecords: [ServiceRecord]

    package init(component: Component, installations: [Installation], serviceRecords: [ServiceRecord]) {
        self.component = component
        self.installations = Self.reading(installations, retired: component.retired)
        self.serviceRecords = serviceRecords
    }

    /// Stored installations as Core reads them. Edits merged from two devices can store
    /// installations that break the rules (ADR-0009), and reading never fails over it
    /// (ADR-0034): in start order (then by `UUID`), each ends no later than the next one's
    /// start, and an open one on a retired component ends at its retirement.
    private static func reading(_ stored: [Installation], retired: Date?) -> [Installation] {
        var read = stored.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        for index in read.indices.dropLast() {
            let nextStart = read[index + 1].start
            if read[index].end.map({ $0 > nextStart }) ?? true {
                read[index].end = nextStart
            }
        }
        if let retired, let last = read.indices.last, read[last].end == nil {
            read[last].end = retired
        }
        return read
    }
}
