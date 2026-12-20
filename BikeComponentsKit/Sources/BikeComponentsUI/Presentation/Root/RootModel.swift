import BikeComponentsCore
import Foundation
import Observation

/// The root screen (ADR-0014): the sidebar's bikes and its fixed entries, Spares & retired
/// (ADR-0034) and Strava, the selection, the detail column's model, built whenever the selection
/// changes, and the screens pushed over it. The model never selects on its own.
@Observable
public final class RootModel {
    /// A sidebar entry.
    enum Selection: Hashable {
        case bike(UUID)
        case spares
        case strava
    }

    /// A screen pushed in the detail column (ADR-0014).
    enum Route: Hashable {
        /// From the bike screen's or Spares & retired's list (ADR-0034).
        case component(UUID)
    }

    /// The selected entry's screen.
    enum Detail {
        case bike(BikeModel)
        case spares(SparesModel)
        case strava(StravaModel)
    }

    /// A bike in the sidebar, under its name shown (ADR-0026).
    struct SidebarBike: Equatable, Identifiable {
        let id: UUID
        let name: BikeName
    }

    /// The sidebar's bikes.
    enum Bikes: Equatable {
        case loading
        /// By name shown, case-insensitive and numeric; unnamed bikes last. Ties by `UUID`.
        case shown([SidebarBike])
        case failed(RepositoryError)
    }

    /// The sheet the root screen presents (ADR-0014).
    enum Sheet: Identifiable, Hashable {
        /// The link sheet, linking a Strava bike as a new bike.
        case linkNewBike

        var id: Self {
            self
        }
    }

    private(set) var bikes = Bikes.loading
    var sheet: Sheet?
    /// Bound to the sidebar's list. A new value rebuilds the detail, with no port call, and
    /// clears the path.
    var selection: Selection? {
        didSet {
            if selection != oldValue {
                detail = makeDetail(selection)
                path = []
            }
        }
    }

    private(set) var detail: Detail?
    /// Bound to the detail column's stack, which pushes with `NavigationLink(value:)`.
    var path: [Route] = []

    let syncModel: SyncModel
    private let bikeRepository: any BikeRepository
    private let cache: any StravaCache
    private let now: () -> Date
    private let makeBikeModel: (UUID) -> BikeModel
    private let makeSparesModel: () -> SparesModel
    private let makeStravaModel: () -> StravaModel
    private let makeLinkBikeModel: (LinkBikeModel.Target) -> LinkBikeModel
    /// The model of a `.component(id)` route's screen, which its view keeps (ADR-0014).
    let makeComponentModel: (UUID) -> ComponentModel

    public init(
        bikeRepository: any BikeRepository,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
        makeBikeModel: @escaping (UUID) -> BikeModel,
        makeSparesModel: @escaping () -> SparesModel,
        makeStravaModel: @escaping () -> StravaModel,
        makeLinkBikeModel: @escaping (LinkBikeModel.Target) -> LinkBikeModel,
        makeComponentModel: @escaping (UUID) -> ComponentModel,
    ) {
        self.bikeRepository = bikeRepository
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
        self.makeBikeModel = makeBikeModel
        self.makeSparesModel = makeSparesModel
        self.makeStravaModel = makeStravaModel
        self.makeLinkBikeModel = makeLinkBikeModel
        self.makeComponentModel = makeComponentModel
    }

    /// The sidebar's add button: link a Strava bike as a new bike.
    func showLink() {
        sheet = .linkNewBike
    }

    /// The link sheet's model, which its view keeps (ADR-0014).
    func makeLinkModel() -> LinkBikeModel {
        makeLinkBikeModel(.newBike)
    }

    /// The detail's saved writes, so the view reloads the sidebar after them (ADR-0014). The
    /// Strava screen's writes move `syncModel.savedChanges` instead, and Spares & retired's
    /// component writes don't change the sidebar (ADR-0034). Only the current detail's
    /// counter is read: a write that finishes after the selection changed isn't seen until the
    /// sidebar's next reload, and replacing the detail after a write reloads the sidebar once more.
    var detailSavedChanges: Int {
        switch detail {
        case let .bike(bikeModel): bikeModel.savedChanges
        case .spares, .strava, nil: 0
        }
    }

    /// Reads the bikes and the cache for their names shown. The view calls it on appearing and
    /// whenever `syncModel.savedChanges` or `detailSavedChanges` moves (ADR-0008, ADR-0014). A
    /// selected bike that is gone clears the selection (ADR-0014).
    func load() async {
        do throws(RepositoryError) {
            let stored = try await bikeRepository.bikes()
            let snapshot = try await cache.load()
            let date = now()
            let shown = stored
                .map { SidebarBike(id: $0.id, name: BikeDetails($0, snapshot: snapshot, now: date).name) }
                .sorted(by: Self.sidebarOrder)
            bikes = .shown(shown)
            if case let .bike(id) = selection, !shown.contains(where: { $0.id == id }) {
                selection = nil
            }
        } catch {
            bikes = .failed(error)
        }
    }

    private func makeDetail(_ selection: Selection?) -> Detail? {
        switch selection {
        case let .bike(id): .bike(makeBikeModel(id))
        case .spares: .spares(makeSparesModel())
        case .strava: .strava(makeStravaModel())
        case nil: nil
        }
    }

    private static func sidebarOrder(_ lhs: SidebarBike, _ rhs: SidebarBike) -> Bool {
        switch (lhs.name, rhs.name) {
        case let (.named(left), .named(right)):
            let order = left.compare(right, options: [.caseInsensitive, .numeric])
            if order != .orderedSame {
                return order == .orderedAscending
            }
        case (.named, .unnamed):
            return true
        case (.unnamed, .named):
            return false
        case (.unnamed, .unnamed):
            break
        }
        return lhs.id < rhs.id
    }
}
