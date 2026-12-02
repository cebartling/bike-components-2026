import BikeComponentsCore
import Foundation
import Observation

/// The Strava screen: the connection, the sync and the cached Strava bikes (ADR-0024,
/// ADR-0025). It shows `SyncModel`'s sync status and asks it to sync and disconnect; the
/// connect sheet's model comes from a factory (ADR-0010, ADR-0014).
@Observable
public final class StravaModel {
    /// The cached Strava bikes, as the screen shows them.
    enum Bikes: Equatable {
        case loading
        /// No sync completed in the last 48 hours, so nothing cached is shown (ADR-0024).
        case syncNeeded
        /// The primary bike first, then by name.
        case shown([StravaBike])
        case failed(RepositoryError)
    }

    /// The sheet the screen presents (ADR-0014).
    enum Sheet: Identifiable, Hashable {
        case connect

        var id: Self {
            self
        }
    }

    private(set) var status: ConnectionStatus?
    private(set) var bikes = Bikes.loading
    var sheet: Sheet?
    /// The last disconnect's result, for its confirmation or alert. Never a cancellation.
    private(set) var disconnectResult: Result<DisconnectOutcome, DisconnectError>?

    let syncModel: SyncModel
    let makeConnectModel: () -> ConnectStravaModel
    private let connection: any SourceConnection
    private let cache: any StravaCache
    private let now: () -> Date

    public init(
        connection: any SourceConnection,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
        makeConnectModel: @escaping () -> ConnectStravaModel,
    ) {
        self.connection = connection
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
        self.makeConnectModel = makeConnectModel
    }

    /// Reads the connection and the cache. The view calls it on appearing and whenever
    /// `syncModel.savedChanges` moves (ADR-0008).
    func load() async {
        status = await connection.status()
        do throws(RepositoryError) {
            let snapshot = try await cache.load()
            guard SyncPolicy.showsCachedData(lastCompletedSync: snapshot.state.lastCompletedSync, now: now()) else {
                bikes = .syncNeeded
                return
            }
            bikes = .shown(snapshot.bikes.values.map(\.value).sorted(by: Self.listOrder))
        } catch {
            bikes = .failed(error)
        }
    }

    func showConnect() {
        sheet = .connect
    }

    func syncNow() async {
        await syncModel.syncNow()
    }

    /// Disconnects through `SyncModel`, keeps the result for the view and reloads.
    func disconnect() async {
        let result = await syncModel.disconnect()
        // ADR-0011: a cancellation is no failure.
        if case .failure(.source(.cancelled)) = result {
            disconnectResult = nil
        } else {
            disconnectResult = result
        }
        await load()
    }

    /// The confirmation or alert was closed.
    func dismissDisconnectResult() {
        disconnectResult = nil
    }

    private static func listOrder(_ lhs: StravaBike, _ rhs: StravaBike) -> Bool {
        if lhs.isPrimary != rhs.isPrimary {
            return lhs.isPrimary
        }
        return lhs.name.compare(rhs.name, options: [.caseInsensitive, .numeric]) == .orderedAscending
    }
}
