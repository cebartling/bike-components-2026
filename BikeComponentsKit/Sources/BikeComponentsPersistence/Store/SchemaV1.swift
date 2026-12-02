import Foundation
import SwiftData

/// The store's first schema (ADR-0007). Frozen once it reaches a TestFlight build; once it is
/// deployed to CloudKit production, later versions only add models and attributes (ADR-0009).
/// CloudKit's rules: every attribute optional, no unique constraints (Core enforces them).
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [BikeRecord.self]
    }

    /// A bike as app data (ADR-0024): no Strava field but its optional gear ID.
    @Model
    final class BikeRecord {
        /// The domain `UUID`, which the adapter finds records by (ADR-0007).
        var uuid: UUID?
        var gearID: String?
        /// The user's own name for the bike (ADR-0026).
        var name: String?

        init(uuid: UUID?, gearID: String?, name: String?) {
            self.uuid = uuid
            self.gearID = gearID
            self.name = name
        }
    }
}

/// The current version's bike record.
typealias BikeRecord = SchemaV1.BikeRecord
