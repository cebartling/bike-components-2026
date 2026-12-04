/// Merges bikes that share a Strava gear ID, which other devices' imports create (ADR-0009).
/// It scans every bike. It runs under `SyncModel`'s one-at-a-time guard (ADR-0025): at the
/// start of every sync, and when the app becomes active.
package struct ReconcileBikes: Sendable {
    private let repository: any BikeRepository

    package init(repository: any BikeRepository) {
        self.repository = repository
    }

    /// Writes nothing when no bikes share a gear ID. Returns whether it merged, so screens
    /// showing bikes can reload.
    package func run() async throws(RepositoryError) -> Bool {
        let merges = try await BikeMerge.merges(in: repository.bikes())
        guard !merges.isEmpty else { return false }
        try await repository.merge(merges)
        return true
    }
}
