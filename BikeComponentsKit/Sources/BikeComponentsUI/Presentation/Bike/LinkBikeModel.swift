import BikeComponentsCore
import Foundation
import Observation

/// The link sheet (ADR-0030, ADR-0026): the cached Strava bikes no bike is linked to, and for a
/// new bike an optional name. The link runs as `SyncModel`'s work (ADR-0025), so it waits for a
/// sync already running; the sheet can be closed meanwhile and the link still runs.
@Observable
public final class LinkBikeModel {
    /// The bike a Strava bike is linked to.
    public enum Target: Equatable {
        /// A new bike, with the name typed in the sheet.
        case newBike
        /// An existing unlinked bike, which keeps its name (ADR-0026).
        case existingBike(UUID)
    }

    /// The Strava bikes the sheet offers.
    enum Offer: Equatable {
        case loading
        /// The primary bike first, then by name.
        case shown([StravaBike])
        /// No sync completed in the last 48 hours, so nothing cached is offered (ADR-0024).
        case notSynced
        /// Every cached Strava bike is linked already.
        case allLinked
        case failed(RepositoryError)
    }

    /// A failed link, for the sheet's alert (ADR-0011).
    enum Failure: Equatable {
        /// The Strava bike is no longer offered: another bike was linked to it, or cached data
        /// stopped being shown.
        case notOffered
        /// The bike was linked since the sheet opened, by an earlier link that was still waiting
        /// when the sheet closed, or on another device. Nothing was replaced.
        case alreadyLinked
        /// A disconnect was running, so nothing was linked.
        case disconnecting
        case repository(RepositoryError)
    }

    let target: Target
    private(set) var offer = Offer.loading
    /// The chosen Strava bike's gear ID, bound to the sheet's picker.
    var selectedGearID: String?
    /// The new bike's name, bound to the sheet's field. Trimmed when saved; empty is no name.
    var name = ""
    /// From asking for the link until it ends, which can take a sync's time (ADR-0025).
    private(set) var isLinking = false
    private(set) var failure: Failure?

    let syncModel: SyncModel
    private let bikeRepository: any BikeRepository
    private let cache: any StravaCache
    private let now: () -> Date

    public init(
        target: Target,
        bikeRepository: any BikeRepository,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
    ) {
        self.target = target
        self.bikeRepository = bikeRepository
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
    }

    /// The chosen Strava bike, while the list offers it.
    var selectedBike: StravaBike? {
        guard case let .shown(bikes) = offer else { return nil }
        return bikes.first { $0.gearID == selectedGearID }
    }

    var canLink: Bool {
        selectedBike != nil && !isLinking
    }

    /// Reads the bikes and the cache for the link list. The view calls it on appearing and
    /// whenever `syncModel.savedChanges` moves (ADR-0008). A choice no longer offered is dropped.
    func load() async {
        do throws(RepositoryError) {
            let bikes = try await bikeRepository.bikes()
            let snapshot = try await cache.load()
            let date = now()
            if !SyncPolicy.showsCachedData(lastCompletedSync: snapshot.state.lastCompletedSync, now: date) {
                offer = .notSynced
            } else {
                let offered = snapshot.bikesToLink(besides: bikes, now: date).sorted(by: StravaBike.listOrder)
                offer = offered.isEmpty ? .allLinked : .shown(offered)
            }
        } catch {
            offer = .failed(error)
        }
        if selectedBike == nil {
            selectedGearID = nil
        }
    }

    /// Links the chosen Strava bike and answers whether the sheet closes
    /// (`if await model.link() { dismiss() }`, ADR-0014). A bike that is gone closes it too: the
    /// bike screen behind it reloads and shows that (ADR-0031).
    func link() async -> Bool {
        guard let stravaBike = selectedBike, !isLinking else { return false }
        failure = nil
        isLinking = true
        defer { isLinking = false }
        let linkTarget: LinkTarget = switch target {
        case .newBike: .newBike(name: name)
        case let .existingBike(id): .existingBike(id)
        }
        switch await syncModel.link(stravaBike, as: linkTarget) {
        case .linked, .gone:
            return true
        case .notOffered:
            failure = .notOffered
            await load()
            return false
        case .alreadyLinked:
            failure = .alreadyLinked
            return false
        case .dropped:
            failure = .disconnecting
            return false
        case let .failed(error):
            failure = .repository(error)
            return false
        }
    }

    /// The alert was closed.
    func dismissFailure() {
        failure = nil
    }
}
