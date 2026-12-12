import BikeComponentsCore
import Foundation
import os
import SwiftData

/// `ComponentRepository` on the same actor and context as `BikeRepository` (ADR-0034): each
/// user action is one call and one save. A call that finds its component or bike gone, or that
/// Core's rule refuses, writes nothing.
extension AppDataStore: ComponentRepository {
    func components() throws(RepositoryError) -> [ComponentHistory] {
        try fetchComponents().map { record throws(RepositoryError) in try Self.history(of: [record]) }
    }

    func add(_ history: ComponentHistory) throws(RepositoryError) -> ComponentAddOutcome {
        let id = history.component.id
        guard try !fetchComponents().contains(where: { $0.uuid == id }) else {
            Logger.persistence.info("Component add: stored already \(id.uuidString, privacy: .private(mask: .hash))")
            return .added
        }
        let bikes = try fetchBikes()
        let bikeIDs = Set(bikes.compactMap(\.uuid))
        guard history.installations.allSatisfy({ bikeIDs.contains($0.bikeID) }) else {
            Logger.persistence.info("Component add: bikeGone \(id.uuidString, privacy: .private(mask: .hash))")
            return .bikeGone
        }
        try Self.checkKept(history.component)
        let record = ComponentRecord(uuid: id)
        context.insert(record)
        write(history, over: [record], bikes: bikes)
        try save("add")
        Logger.persistence.info("Component added: \(id.uuidString, privacy: .private(mask: .hash))")
        return .added
    }

    /// Every record holding the component's `UUID` is changed, like a bike's: the first's
    /// fields with the installations and service records of all of them make the component.
    func change(_ id: UUID, _ change: ComponentChange, now: Date) throws(RepositoryError) -> ComponentChangeOutcome {
        let matching = try fetchComponents().filter { $0.uuid == id }
        guard !matching.isEmpty else {
            Logger.persistence.info("Component change: componentGone \(id.uuidString, privacy: .private(mask: .hash))")
            return .componentGone
        }
        let bikes = try fetchBikes()
        if let target = change.targetBikeID, !bikes.contains(where: { $0.uuid == target }) {
            Logger.persistence.info("Component change: bikeGone \(id.uuidString, privacy: .private(mask: .hash))")
            return .bikeGone
        }
        var history = try Self.history(of: matching)
        do throws(ComponentRuleError) {
            try history.apply(change, now: now)
        } catch {
            Logger.persistence.info("""
            Component change: refused \(String(describing: error), privacy: .public) \
            \(id.uuidString, privacy: .private(mask: .hash))
            """)
            return .refused(error)
        }
        try Self.checkKept(history.component)
        write(history, over: matching, bikes: bikes)
        try save("change")
        Logger.persistence.info("Component changed: \(id.uuidString, privacy: .private(mask: .hash))")
        return .changed(history)
    }

    /// Its installations and service records go with it (`.cascade`).
    func deleteComponent(_ id: UUID) throws(RepositoryError) {
        let matching = try fetchComponents().filter { $0.uuid == id }
        guard !matching.isEmpty else {
            Logger.persistence.info("Component delete: gone \(id.uuidString, privacy: .private(mask: .hash))")
            return
        }
        for record in matching {
            context.delete(record)
        }
        try save("deleteComponent")
        Logger.persistence.info("Component deleted: \(id.uuidString, privacy: .private(mask: .hash))")
    }

    /// Writes `history` over the component's `records`, so the store reads it back as it is: the
    /// fields that changed, and their readable installations and their service records
    /// inserted, updated or deleted to match, which repairs installations Core read differently
    /// from the ones stored (#83 step 3). Installations waiting for their bike stay as they are
    /// (ADR-0009). A new record goes on the first component record and on its bike in `bikes`.
    func write(_ history: ComponentHistory, over records: [ComponentRecord], bikes: [BikeRecord]) {
        for record in records {
            Self.assign(history.component, to: record)
        }
        let installations = Dictionary(history.installations.map { ($0.id, $0) }) { first, _ in first }
        let storedInstallations = records.flatMap { $0.installations ?? [] }.filter { $0.bike != nil }
        for record in storedInstallations {
            if let installation = record.uuid.flatMap({ installations[$0] }) {
                assignIfChanged(installation.start, to: \.start, of: record)
                assignIfChanged(installation.end, to: \.end, of: record)
            } else {
                context.delete(record)
            }
        }
        let storedInstallationIDs = Set(storedInstallations.compactMap(\.uuid))
        for installation in history.installations where !storedInstallationIDs.contains(installation.id) {
            let record = InstallationRecord(uuid: installation.id, start: installation.start, end: installation.end)
            context.insert(record)
            record.component = records.first
            record.bike = bikes.first { $0.uuid == installation.bikeID }
        }
        let serviceRecords = Dictionary(history.serviceRecords.map { ($0.id, $0) }) { first, _ in first }
        let storedServiceRecords = records.flatMap { $0.serviceRecords ?? [] }
        for record in storedServiceRecords {
            if let serviceRecord = record.uuid.flatMap({ serviceRecords[$0] }) {
                assignIfChanged(serviceRecord.date, to: \.date, of: record)
                assignIfChanged(serviceRecord.notes, to: \.notes, of: record)
            } else {
                context.delete(record)
            }
        }
        let storedServiceRecordIDs = Set(storedServiceRecords.compactMap(\.uuid))
        for serviceRecord in history.serviceRecords where !storedServiceRecordIDs.contains(serviceRecord.id) {
            let record = ServiceRecordRecord(
                uuid: serviceRecord.id,
                date: serviceRecord.date,
                notes: serviceRecord.notes,
            )
            context.insert(record)
            record.component = records.first
        }
    }

    func fetchComponents() throws(RepositoryError) -> [ComponentRecord] {
        do {
            return try context.fetch(FetchDescriptor<ComponentRecord>())
        } catch {
            throw Self.failure("Store fetch", error)
        }
    }

    /// The component `records` hold, as Core reads it: the first's fields, with every record's
    /// installations and service records. An installation waiting for its bike is skipped
    /// (ADR-0009); one waiting for its component, or a service record that is, isn't reached
    /// from a component. Any other record that can't make a Core value throws (ADR-0007).
    static func history(of records: [ComponentRecord]) throws(RepositoryError) -> ComponentHistory {
        guard let first = records.first else {
            preconditionFailure("A component's history is read from at least one record")
        }
        let component = try component(from: first)
        var installations: [Installation] = []
        var serviceRecords: [ServiceRecord] = []
        for record in records {
            for installation in record.installations ?? [] {
                if let read = try Self.installation(from: installation, of: component.id) {
                    installations.append(read)
                }
            }
            for serviceRecord in record.serviceRecords ?? [] {
                try serviceRecords.append(Self.serviceRecord(from: serviceRecord, of: component.id))
            }
        }
        return ComponentHistory(component: component, installations: installations, serviceRecords: serviceRecords)
    }

    /// The units an interval's distance is typed in (ADR-0018), the ones the store reads back.
    private static var distanceUnits: [UnitLength] {
        [.kilometers, .miles]
    }

    /// Refuses a component the store couldn't read back, before anything is written: a
    /// distance in a unit it doesn't keep would make the record unreadable on every device.
    /// Intervals are typed in km or mi (ADR-0018), so another unit is a bug in our own code.
    private static func checkKept(_ component: Component) throws(RepositoryError) {
        guard let unit = component.interval?.distance?.unit, !distanceUnits.contains(unit) else { return }
        Logger.persistence.fault("Store write: storeFailed, a distance in \(unit.symbol, privacy: .public)")
        throw .storeFailed(detail: "Store write: a distance in \(unit.symbol) can't be kept")
    }

    /// Assigns only the fields that changed, like a bike's save.
    private static func assign(_ component: Component, to record: ComponentRecord) {
        let interval = component.interval
        assignIfChanged(component.kind.rawValue, to: \.kind, of: record)
        assignIfChanged(component.name, to: \.name, of: record)
        assignIfChanged(component.brand, to: \.brand, of: record)
        assignIfChanged(component.model, to: \.model, of: record)
        assignIfChanged(component.notes, to: \.notes, of: record)
        assignIfChanged(component.purchased, to: \.purchased, of: record)
        assignIfChanged(component.retired, to: \.retired, of: record)
        assignIfChanged(interval?.distance?.value, to: \.intervalDistance, of: record)
        assignIfChanged(interval?.distance?.unit.symbol, to: \.intervalDistanceUnit, of: record)
        assignIfChanged(interval?.rideTime.map { $0 / .seconds(1) }, to: \.intervalRideTimeSeconds, of: record)
        assignIfChanged(interval?.months, to: \.intervalMonths, of: record)
    }

    private static func component(from record: ComponentRecord) throws(RepositoryError) -> Component {
        guard let uuid = record.uuid else { throw unreadable("ComponentRecord", "without a uuid") }
        guard let rawKind = record.kind else { throw unreadable("ComponentRecord", "without a kind") }
        guard let kind = ComponentKind(rawValue: rawKind) else {
            throw unreadable("ComponentRecord", "with an unknown kind: \(rawKind)")
        }
        return try Component(
            id: uuid,
            kind: kind,
            name: record.name,
            brand: record.brand,
            model: record.model,
            notes: record.notes,
            purchased: record.purchased,
            retired: record.retired,
            interval: interval(of: record),
        )
    }

    private static func interval(of record: ComponentRecord) throws(RepositoryError) -> ServiceInterval? {
        let distance: Measurement<UnitLength>?
        switch (record.intervalDistance, record.intervalDistanceUnit) {
        case (nil, nil):
            distance = nil
        case let (value?, symbol?):
            guard let unit = distanceUnits.first(where: { $0.symbol == symbol }) else {
                throw unreadable("ComponentRecord", "with an unknown distance unit: \(symbol)")
            }
            distance = Measurement(value: value, unit: unit)
        case (_?, nil), (nil, _?):
            throw unreadable("ComponentRecord", "with a distance missing its value or unit")
        }
        let rideTime = record.intervalRideTimeSeconds.map { Duration.seconds($0) }
        guard distance != nil || rideTime != nil || record.intervalMonths != nil else { return nil }
        let interval = ServiceInterval(distance: distance, rideTime: rideTime, months: record.intervalMonths)
        guard let interval else { throw unreadable("ComponentRecord", "with an invalid service interval") }
        return interval
    }

    /// `nil` for an installation waiting for its bike (ADR-0009): incomplete, not unreadable.
    private static func installation(
        from record: InstallationRecord,
        of componentID: UUID,
    ) throws(RepositoryError) -> Installation? {
        guard let bike = record.bike else { return nil }
        guard let uuid = record.uuid else { throw unreadable("InstallationRecord", "without a uuid") }
        guard let start = record.start else { throw unreadable("InstallationRecord", "without a start") }
        let bikeID = try Self.bike(from: bike).id
        return Installation(id: uuid, componentID: componentID, bikeID: bikeID, start: start, end: record.end)
    }

    private static func serviceRecord(
        from record: ServiceRecordRecord,
        of componentID: UUID,
    ) throws(RepositoryError) -> ServiceRecord {
        guard let uuid = record.uuid else { throw unreadable("ServiceRecordRecord", "without a uuid") }
        guard let date = record.date else { throw unreadable("ServiceRecordRecord", "without a date") }
        return ServiceRecord(id: uuid, componentID: componentID, date: date, notes: record.notes)
    }

    /// Logs the record that can't make a Core value once, where it is mapped (ADR-0016), and
    /// returns its error. `problem` names fields and stored values, never user data.
    private static func unreadable(_ record: String, _ problem: String) -> RepositoryError {
        Logger.persistence.error("\(record, privacy: .public): unreadableRecord, \(problem, privacy: .public)")
        return .unreadableRecord(detail: "\(record) \(problem)")
    }
}

/// Assigns `value` only where it differs: an assignment marks a record changed even when the
/// value is the same, and every changed record is exported to CloudKit again.
private func assignIfChanged<Record, Value: Equatable>(
    _ value: Value,
    to keyPath: ReferenceWritableKeyPath<Record, Value>,
    of record: Record,
) {
    if record[keyPath: keyPath] != value {
        record[keyPath: keyPath] = value
    }
}
