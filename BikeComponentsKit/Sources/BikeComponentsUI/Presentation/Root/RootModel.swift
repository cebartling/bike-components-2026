import BikeComponentsCore
import Foundation
import Observation

/// The root screen (ADR-0014): the sidebar's bikes and Strava entry, the selection, and the
/// detail column's model, built whenever the selection changes. The model never selects on
/// its own.
@Observable
public final class RootModel {
    /// A sidebar entry.
    enum Selection: Hashable {
        case bike(UUID)
        case strava
    }

    /// The selected entry's screen.
    enum Detail {
        /// A placeholder named for the bike, until #4's bike screen (step 4.5).
        case bike(UUID)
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

    private(set) var bikes = Bikes.loading
    /// Bound to the sidebar's list. A new value rebuilds the detail, with no port call.
    var selection: Selection? {
        didSet {
            if selection != oldValue {
                detail = makeDetail(selection)
            }
        }
    }

    private(set) var detail: Detail?

    let syncModel: SyncModel
    private let bikeRepository: any BikeRepository
    private let cache: any StravaCache
    private let now: () -> Date
    private let makeStravaModel: () -> StravaModel

    public init(
        bikeRepository: any BikeRepository,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
        makeStravaModel: @escaping () -> StravaModel,
    ) {
        self.bikeRepository = bikeRepository
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
        self.makeStravaModel = makeStravaModel
    }

    /// Reads the bikes and the cache for their names shown. The view calls it on appearing and
    /// whenever `syncModel.savedChanges` moves (ADR-0008). A selected bike that is gone clears
    /// the selection (ADR-0014).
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

    /// The bike's name shown, or `nil` when the sidebar doesn't list it.
    func name(of id: UUID) -> BikeName? {
        guard case let .shown(shown) = bikes else { return nil }
        return shown.first { $0.id == id }?.name
    }

    private func makeDetail(_ selection: Selection?) -> Detail? {
        switch selection {
        case let .bike(id): .bike(id)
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
