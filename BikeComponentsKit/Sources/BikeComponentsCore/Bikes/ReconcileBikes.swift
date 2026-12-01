/// Merges bikes that share a Strava gear ID, which other devices' imports create (ADR-0009).
/// It scans every bike. It must run under `SyncModel`'s one-at-a-time guard (ADR-0025); that
/// wiring joins with the SwiftData store (#4).
package struct ReconcileBikes: Sendable {
    private let repository: any BikeRepository

    package init(repository: any BikeRepository) {
        self.repository = repository
    }

    /// Writes nothing when no bikes share a gear ID.
    package func run() async throws(RepositoryError) {
        let merges = try await BikeMerge.merges(in: repository.bikes())
        guard !merges.isEmpty else { return }
        try await repository.merge(merges)
    }
}
