import BikeComponentsCore
import Foundation
import Observation

/// The bike screen, the root screen's detail for a bike (ADR-0014): its name shown and Strava's
/// details through Core's lookup (ADR-0026, ADR-0029, ADR-0030), the components on it with their
/// service status and the sheet adding one (ADR-0034), renaming and deleting (ADR-0031). Its bike
/// writes move `savedChanges`, so the root screen reloads the sidebar; no component write changes
/// the sidebar (ADR-0034).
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
        /// In the kinds' order, then by name, case-insensitive and numeric, unnamed last. Ties by
        /// `UUID`.
        let components: [ComponentOnBike]
    }

    /// A component on the bike, with its service status: `nil` when it isn't tracked.
    struct ComponentOnBike: Equatable {
        let component: Component
        let status: ServiceStatus?
    }

    /// A failed action, for its alert (ADR-0011).
    enum Failure: Equatable {
        case rename(RepositoryError)
        case delete(RepositoryError)
    }

    /// The sheet the bike screen presents (ADR-0014).
    enum Sheet: Identifiable, Hashable {
        /// The link sheet, linking a Strava bike to this bike.
        case link
        /// The add-component sheet, adding a component on this bike.
        case addComponent

        var id: Self {
            self
        }
    }

    private(set) var content = Content.loading
    var sheet: Sheet?
    private(set) var failure: Failure?
    /// Counts this screen's writes, and finding its bike gone (deleted elsewhere or merged away),
    /// for the root screen's sidebar reload, which then clears the selection (ADR-0014).
    private(set) var savedChanges = 0

    let id: UUID
    let syncModel: SyncModel
    private let bikeRepository: any BikeRepository
    private let componentRepository: any ComponentRepository
    private let cache: any StravaCache
    private let now: () -> Date
    private let calendar: Calendar
    private let makeLinkBikeModel: (LinkBikeModel.Target) -> LinkBikeModel
    private let makeAddComponentModel: (UUID) -> AddComponentModel

    public init(
        id: UUID,
        bikeRepository: any BikeRepository,
        componentRepository: any ComponentRepository,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
        calendar: Calendar,
        makeLinkBikeModel: @escaping (LinkBikeModel.Target) -> LinkBikeModel,
        makeAddComponentModel: @escaping (UUID) -> AddComponentModel,
    ) {
        self.id = id
        self.bikeRepository = bikeRepository
        self.componentRepository = componentRepository
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
        self.calendar = calendar
        self.makeLinkBikeModel = makeLinkBikeModel
        self.makeAddComponentModel = makeAddComponentModel
    }

    /// Whether the bike is shown and unlinked, so the screen offers the link sheet (ADR-0030).
    var canLink: Bool {
        guard case let .shown(shown) = content else { return false }
        return shown.details.strava == .missing(.unlinked)
    }

    func showLink() {
        sheet = .link
    }

    /// The link sheet's model for this bike, which its view keeps (ADR-0014).
    func makeLinkModel() -> LinkBikeModel {
        makeLinkBikeModel(.existingBike(id))
    }

    func showAddComponent() {
        sheet = .addComponent
    }

    /// The add-component sheet's model for this bike, which its view keeps (ADR-0014).
    func makeAddModel() -> AddComponentModel {
        makeAddComponentModel(id)
    }

    /// Reads the bikes, the cache and the components. The view calls it on appearing, whenever
    /// `syncModel.savedChanges` moves (ADR-0008) and when a sheet closes.
    func load() async {
        do throws(RepositoryError) {
            let bikes = try await bikeRepository.bikes()
            guard let bike = bikes.first(where: { $0.id == id }) else {
                showGone()
                return
            }
            let snapshot = try await cache.load()
            let histories = try await componentRepository.components()
            let date = now()
            let components = histories
                .filter { $0.bikeID == id }
                .sorted(by: Self.listOrder)
                .map { history in
                    ComponentOnBike(
                        component: history.component,
                        status: ComponentWear(history, bikes: bikes, snapshot: snapshot, calendar: calendar, now: date)
                            .status,
                    )
                }
            content = .shown(Shown(
                ownName: bike.name,
                details: BikeDetails(bike, snapshot: snapshot, now: date),
                components: components,
            ))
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

    private static func listOrder(_ left: ComponentHistory, _ right: ComponentHistory) -> Bool {
        if left.component.kind != right.component.kind {
            return kindOrder(left.component.kind) < kindOrder(right.component.kind)
        }
        switch (left.component.name, right.component.name) {
        case let (left?, right?):
            let order = left.compare(right, options: [.caseInsensitive, .numeric])
            if order != .orderedSame {
                return order == .orderedAscending
            }
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        case (nil, nil):
            break
        }
        return left.component.id < right.component.id
    }

    /// The kind's place in Core's fixed list, which holds every kind.
    private static func kindOrder(_ kind: ComponentKind) -> Int {
        ComponentKind.allCases.firstIndex(of: kind) ?? ComponentKind.allCases.endIndex
    }

    /// Counted once, when the screen first finds the bike gone.
    private func showGone() {
        guard content != .gone else { return }
        content = .gone
        savedChanges += 1
    }
}
