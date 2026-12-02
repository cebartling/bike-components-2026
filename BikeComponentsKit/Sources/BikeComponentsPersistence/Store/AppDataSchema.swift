import SwiftData

/// The store's versions and how to migrate between them (ADR-0007): lightweight stages unless
/// data must be transformed, each with a test that reopens an old-version store.
enum AppDataMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}

enum AppDataSchema {
    /// A container for the current schema and the migration plan, as `configuration` says
    /// where and how to keep the store.
    static func container(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: Schema(versionedSchema: SchemaV1.self),
            migrationPlan: AppDataMigrationPlan.self,
            configurations: configuration,
        )
    }
}
