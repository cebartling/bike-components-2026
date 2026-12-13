import Foundation
import SwiftData

/// The store's first schema (ADR-0007). Frozen once it reaches a TestFlight build; once it is
/// deployed to CloudKit production, later versions only add models and attributes (ADR-0009).
/// CloudKit's rules: every attribute optional, every relationship optional with an inverse, no
/// unique constraints (Core enforces them) and no `.deny` delete rules.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [BikeRecord.self, ComponentRecord.self, InstallationRecord.self, ServiceRecordRecord.self]
    }

    /// A bike as app data (ADR-0024): no Strava field but its optional gear ID.
    @Model
    final class BikeRecord {
        /// The domain `UUID`, which the adapter finds records by (ADR-0007).
        var uuid: UUID?
        var gearID: String?
        /// The user's own name for the bike (ADR-0026).
        var name: String?
        /// `.nullify`, not `.cascade` (ADR-0034): a merge moves the losers' installations to the
        /// winner before deleting the losers, and another device can receive the deletion first.
        /// Its installations then wait without a bike for their move instead of being deleted.
        /// Deleting a bike deletes its installations explicitly.
        @Relationship(deleteRule: .nullify, inverse: \InstallationRecord.bike)
        var installations: [InstallationRecord]?

        init(uuid: UUID?, gearID: String?, name: String?) {
            self.uuid = uuid
            self.gearID = gearID
            self.name = name
        }
    }

    /// A component (ADR-0034). Which bike it is on comes from its installations.
    @Model
    final class ComponentRecord {
        var uuid: UUID?
        /// `ComponentKind`'s raw value.
        var kind: String?
        var name: String?
        var brand: String?
        var model: String?
        var notes: String?
        var purchased: Date?
        var retired: Date?
        /// The interval's distance, in `intervalDistanceUnit`: kept in the unit typed (ADR-0018).
        var intervalDistance: Double?
        /// The `UnitLength` symbol of `intervalDistance`.
        var intervalDistanceUnit: String?
        var intervalRideTimeSeconds: Double?
        var intervalMonths: Int?
        /// A component's installations and service records go with it.
        @Relationship(deleteRule: .cascade, inverse: \InstallationRecord.component)
        var installations: [InstallationRecord]?
        @Relationship(deleteRule: .cascade, inverse: \ServiceRecordRecord.component)
        var serviceRecords: [ServiceRecordRecord]?

        /// Its other attributes start empty: the store assigns the ones a component has.
        init(uuid: UUID?) {
            self.uuid = uuid
        }
    }

    /// A window of time a component spent on a bike (ADR-0034). Its component or its bike is
    /// `nil` while it hasn't arrived from another device (ADR-0009), and its bike is too once a
    /// merge's loser is deleted here before the installation's move arrives.
    @Model
    final class InstallationRecord {
        var uuid: UUID?
        var start: Date?
        var end: Date?
        var component: ComponentRecord?
        var bike: BikeRecord?

        init(uuid: UUID?, start: Date?, end: Date?) {
            self.uuid = uuid
            self.start = start
            self.end = end
        }
    }

    /// A service done on a component (ADR-0034). Its component is `nil` while it hasn't arrived
    /// from another device (ADR-0009).
    @Model
    final class ServiceRecordRecord {
        var uuid: UUID?
        var date: Date?
        var notes: String?
        var component: ComponentRecord?

        init(uuid: UUID?, date: Date?, notes: String?) {
            self.uuid = uuid
            self.date = date
            self.notes = notes
        }
    }
}

/// The current version's records.
typealias BikeRecord = SchemaV1.BikeRecord
typealias ComponentRecord = SchemaV1.ComponentRecord
typealias InstallationRecord = SchemaV1.InstallationRecord
typealias ServiceRecordRecord = SchemaV1.ServiceRecordRecord
