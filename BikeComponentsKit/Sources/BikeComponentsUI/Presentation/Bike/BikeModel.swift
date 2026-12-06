import BikeComponentsCore
import Foundation
import Observation

/// The bike screen, the root screen's detail for a bike (ADR-0014): its name shown and Strava's
/// details through Core's lookup (ADR-0026, ADR-0029, ADR-0030), renaming and deleting
/// (ADR-0031). Its writes move `savedChanges`, so the root screen reloads the sidebar.
@Observable
public final class BikeModel {
    /// What the screen shows.
    enum Content: Equatable {
        case loading
        case shown(Shown)
        /// Deleted, on this device or another, or merged away: not an error (ADR-0014).
        case gone
        case failed(RepositoryError)
    }

    struct Shown: Equatable {
        /// The name the user typed (ADR-0026), which a rename starts from.
        let ownName: String?
        let details: BikeDetails
    }

    /// A failed action, for its alert (ADR-0011).
    enum Failure: Equatable {
        case rename(RepositoryError)
        case delete(RepositoryError)
    }

    private(set) var content = Content.loading
    private(set) var failure: Failure?
    /// Counts this screen's writes, and finding its bike gone (deleted elsewhere or merged away),
    /// for the root screen's sidebar reload, which then clears the selection (ADR-0014).
    private(set) var savedChanges = 0

    let id: UUID
    let syncModel: SyncModel
    private let bikeRepository: any BikeRepository
    private let cache: any StravaCache
    private let now: () -> Date

    public init(
        id: UUID,
        bikeRepository: any BikeRepository,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
    ) {
        self.id = id
        self.bikeRepository = bikeRepository
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
    }

    /// Reads the bike and the cache. The view calls it on appearing and whenever
    /// `syncModel.savedChanges` moves (ADR-0008).
    func load() async {
        do throws(RepositoryError) {
            guard let bike = try await bikeRepository.bikes().first(where: { $0.id == id }) else {
                showGone()
                return
            }
            let snapshot = try await cache.load()
            content = .shown(Shown(ownName: bike.name, details: BikeDetails(bike, snapshot: snapshot, now: now())))
        } catch {
            content = .failed(error)
        }
    }

    /// Writes the name alone, so a stale copy of the bike can't undo a link (ADR-0026). An empty
    /// name clears it.
    func rename(to name: String) async {
        do throws(RepositoryError) {
            switch try await bikeRepository.rename(id, to: name) {
            case .saved:
                savedChanges += 1
                await load()
            case .gone:
                showGone()
            }
        } catch {
            failure = .rename(error)
        }
    }

    /// Deletes the bike everywhere (ADR-0031). The sidebar's reload then finds it gone and
    /// clears the selection (ADR-0014); until then, or if that reload fails, the screen shows it
    /// gone.
    func delete() async {
        do throws(RepositoryError) {
            try await bikeRepository.delete(id)
            showGone()
        } catch {
            failure = .delete(error)
        }
    }

    /// The failure's alert was closed.
    func dismissFailure() {
        failure = nil
    }

    /// Counted once, when the screen first finds the bike gone.
    private func showGone() {
        guard content != .gone else { return }
        content = .gone
        savedChanges += 1
    }
}
