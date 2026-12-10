import Foundation

/// A component with its installations and service records (ADR-0034).
///
/// Its mutating methods are the rules for changing them. `ComponentRepository` implementations
/// apply them, so the rules are tested here and not in each adapter. A rule method checks only
/// the change it makes, against the installations as Core reads them, and a refused change
/// leaves the history as it was.
package struct ComponentHistory: Sendable, Equatable {
    package private(set) var component: Component
    /// As Core reads them (`reading(_:retired:)`): in start order, then by `UUID`.
    package private(set) var installations: [Installation]
    /// In date order, then by `UUID`, so a history a change returns is the one the store reads
    /// back, whatever order it fetches them in.
    package private(set) var serviceRecords: [ServiceRecord]

    package init(component: Component, installations: [Installation], serviceRecords: [ServiceRecord]) {
        self.component = component
        self.installations = Self.reading(installations, retired: component.retired)
        self.serviceRecords = serviceRecords.sorted(by: Self.dateOrder)
    }

    /// The bike the component is on: its open installation's, as Core reads them. `nil` for a
    /// spare or a retired component.
    package var bikeID: UUID? {
        openIndex.map { installations[$0].bikeID }
    }

    /// Replaces the component's kind, text fields, purchase date and interval with `edited`'s.
    /// Its `UUID` and retirement stay: a retirement can't be undone (ADR-0034), and a copy edited
    /// before one mustn't undo it, nor retire the component without `retire(at:now:)`'s rules.
    package mutating func edit(_ edited: Component) {
        component = Component(
            id: component.id,
            kind: edited.kind,
            name: edited.name,
            brand: edited.brand,
            model: edited.model,
            notes: edited.notes,
            purchased: edited.purchased,
            retired: component.retired,
            interval: edited.interval,
        )
    }

    /// Installs a spare on a bike, open from `start`. Backdating is allowed: it is how a part
    /// already on a bike gets its earlier rides.
    package mutating func install(on bikeID: UUID, at start: Date, now: Date) throws(ComponentRuleError) {
        guard component.retired == nil else { throw .retired }
        guard openIndex == nil else { throw .alreadyInstalled }
        guard start <= now else { throw .afterNow }
        // Core orders installations that start together by `UUID`, and the new one's is random,
        // so sharing a start (only a zero-length installation from a merge can) would be decided
        // by chance.
        guard !installations.contains(where: { $0.start == start }) else { throw .overlaps }
        let installation = Installation(id: UUID(), componentID: component.id, bikeID: bikeID, start: start, end: nil)
        try keep(installations + [installation])
    }

    /// Ends the open installation at `time` and opens one on another bike at the same time.
    package mutating func move(to bikeID: UUID, at time: Date, now: Date) throws(ComponentRuleError) {
        let open = try openIndexToEnd(at: time, now: now)
        installations[open].end = time
        insert(on: bikeID, at: time)
    }

    /// Ends the open installation at `time`, which makes the component a spare.
    package mutating func remove(at time: Date, now: Date) throws(ComponentRuleError) {
        let open = try openIndexToEnd(at: time, now: now)
        installations[open].end = time
    }

    /// Changes an installation's start and end. A `nil` end opens it, which only the latest can be.
    package mutating func editInstallation(
        _ id: UUID,
        start: Date,
        end: Date?,
        now: Date,
    ) throws(ComponentRuleError) {
        guard let index = installations.firstIndex(where: { $0.id == id }) else { throw .installationGone }
        guard start <= now, (end ?? now) <= now else { throw .afterNow }
        if let end, end <= start {
            throw .endNotAfterStart
        }
        if let retired = component.retired {
            guard let end else { throw .retired }
            guard end <= retired else { throw .afterRetirement }
        }
        var changed = installations
        changed[index].start = start
        changed[index].end = end
        try keep(changed)
    }

    /// Deletes an installation. One that is gone already changes nothing.
    package mutating func deleteInstallation(_ id: UUID) {
        installations.removeAll { $0.id == id }
    }

    /// Retires the component at `time`, ending its open installation then. A retired component
    /// keeps its installations and service records, and can't be installed, moved or removed.
    package mutating func retire(at time: Date, now: Date) throws(ComponentRuleError) {
        guard component.retired == nil else { throw .retired }
        guard time <= now else { throw .afterNow }
        var retiring = installations
        if let open = openIndex {
            guard time > retiring[open].start else { throw .endNotAfterStart }
            retiring[open].end = time
        }
        guard retiring.allSatisfy({ ($0.end ?? .distantFuture) <= time }) else { throw .afterRetirement }
        installations = retiring
        component.retired = time
    }

    /// Logs a service at `date`. A retired component's service can still be logged.
    package mutating func addServiceRecord(at date: Date, notes: String?, now: Date) throws(ComponentRuleError) {
        guard date <= now else { throw .afterNow }
        serviceRecords.append(ServiceRecord(id: UUID(), componentID: component.id, date: date, notes: notes))
        serviceRecords.sort(by: Self.dateOrder)
    }

    /// Changes a service record's date and notes.
    package mutating func editServiceRecord(
        _ id: UUID,
        date: Date,
        notes: String?,
        now: Date,
    ) throws(ComponentRuleError) {
        guard let index = serviceRecords.firstIndex(where: { $0.id == id }) else { throw .serviceRecordGone }
        guard date <= now else { throw .afterNow }
        serviceRecords[index] = ServiceRecord(id: id, componentID: component.id, date: date, notes: notes)
        serviceRecords.sort(by: Self.dateOrder)
    }

    /// Deletes a service record. One that is gone already changes nothing.
    package mutating func deleteServiceRecord(_ id: UUID) {
        serviceRecords.removeAll { $0.id == id }
    }

    /// When the service interval started (ADR-0034): at the latest service, else at the
    /// earliest installation. `nil` for a component never installed or serviced.
    package var intervalStart: Date? {
        serviceRecords.map(\.date).max() ?? installations.first?.start
    }

    /// The open installation's index. The component is on that installation's bike.
    private var openIndex: Int? {
        installations.lastIndex { $0.end == nil }
    }

    /// The open installation's index, after checking it can end at `time` for a move or a removal.
    private func openIndexToEnd(at time: Date, now: Date) throws(ComponentRuleError) -> Int {
        guard component.retired == nil else { throw .retired }
        guard let open = openIndex else { throw .notInstalled }
        guard time <= now else { throw .afterNow }
        guard time > installations[open].start else { throw .endNotAfterStart }
        return open
    }

    /// Keeps the installations after an install or an edit if Core reads them as they are, so
    /// the history stays what re-reading it gives. Otherwise the change overlaps another
    /// installation as Core reads them: it shares time with one, runs past the start of a
    /// zero-length one from a merge, or is open without being the latest.
    private mutating func keep(_ changed: [Installation]) throws(ComponentRuleError) {
        let sorted = changed.sorted(by: Self.startOrder)
        guard Self.reading(sorted, retired: component.retired) == sorted else { throw .overlaps }
        installations = sorted
    }

    /// Adds an open installation on `bikeID` from `start`, for a move, keeping the start order.
    /// It can't overlap: it starts after the open installation it follows, which is the latest.
    private mutating func insert(on bikeID: UUID, at start: Date) {
        let installation = Installation(id: UUID(), componentID: component.id, bikeID: bikeID, start: start, end: nil)
        installations.append(installation)
        installations.sort(by: Self.startOrder)
    }

    /// Stored installations as Core reads them. Edits merged from two devices can store
    /// installations that break the rules (ADR-0009), and reading never fails over it
    /// (ADR-0034): in start order (then by `UUID`), each ends no later than the next one's
    /// start, and an open one on a retired component ends at its retirement.
    private static func reading(_ stored: [Installation], retired: Date?) -> [Installation] {
        var read = stored.sorted(by: startOrder)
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

    private static func startOrder(_ lhs: Installation, _ rhs: Installation) -> Bool {
        (lhs.start, lhs.id) < (rhs.start, rhs.id)
    }

    private static func dateOrder(_ lhs: ServiceRecord, _ rhs: ServiceRecord) -> Bool {
        (lhs.date, lhs.id) < (rhs.date, rhs.id)
    }
}
