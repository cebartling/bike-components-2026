import BikeComponentsCore
import Foundation
import Observation

/// The Spares & retired screen, the root screen's detail for its fixed entry (ADR-0014,
/// ADR-0034): the spares with their service status, the retired components, and the sheet
/// adding a spare. No component write changes the sidebar (ADR-0034), so it counts no writes.
@Observable
public final class SparesModel {
    /// What the screen shows.
    enum Content: Equatable {
        case loading
        case shown(Shown)
        case failed(RepositoryError)
    }

    /// Each list in the kinds' order, then by name, case-insensitive and numeric, unnamed last.
    /// Ties by `UUID`.
    struct Shown: Equatable {
        let spares: [Spare]
        /// Retired components have no status (ADR-0034).
        let retired: [Component]
    }

    /// A spare, with its service status: `nil` when it isn't tracked.
    struct Spare: Equatable {
        let component: Component
        let status: ServiceStatus?
    }

    /// The sheet the screen presents (ADR-0014).
    enum Sheet: Identifiable, Hashable {
        /// The add-component sheet, adding a spare.
        case addSpare

        var id: Self {
            self
        }
    }

    private(set) var content = Content.loading
    var sheet: Sheet?

    let syncModel: SyncModel
    private let bikeRepository: any BikeRepository
    private let componentRepository: any ComponentRepository
    private let cache: any StravaCache
    private let now: () -> Date
    private let calendar: Calendar
    private let makeAddComponentModel: (AddComponentModel.Target) -> AddComponentModel

    public init(
        bikeRepository: any BikeRepository,
        componentRepository: any ComponentRepository,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
        calendar: Calendar,
        makeAddComponentModel: @escaping (AddComponentModel.Target) -> AddComponentModel,
    ) {
        self.bikeRepository = bikeRepository
        self.componentRepository = componentRepository
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
        self.calendar = calendar
        self.makeAddComponentModel = makeAddComponentModel
    }

    func showAddSpare() {
        sheet = .addSpare
    }

    /// The add-component sheet's model for a spare, which its view keeps (ADR-0014).
    func makeAddModel() -> AddComponentModel {
        makeAddComponentModel(.spare)
    }

    /// Reads the components, and the bikes and the cache for the spares' wear: a spare counts the
    /// rides from its earlier installations. The view calls it on appearing, whenever
    /// `syncModel.savedChanges` moves (ADR-0008) and when the sheet closes.
    func load() async {
        do throws(RepositoryError) {
            let bikes = try await bikeRepository.bikes()
            let snapshot = try await cache.load()
            let histories = try await componentRepository.components().sorted(by: ComponentHistory.listOrder)
            let date = now()
            let spares = histories
                .filter { $0.bikeID == nil && $0.component.retired == nil }
                .map { history in
                    Spare(
                        component: history.component,
                        status: ComponentWear(history, bikes: bikes, snapshot: snapshot, calendar: calendar, now: date)
                            .status,
                    )
                }
            let retired = histories.map(\.component).filter { $0.retired != nil }
            content = .shown(Shown(spares: spares, retired: retired))
        } catch {
            content = .failed(error)
        }
    }
}
