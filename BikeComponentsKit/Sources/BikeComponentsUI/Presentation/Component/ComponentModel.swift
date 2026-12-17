import BikeComponentsCore
import Foundation
import Observation

/// The component screen, pushed in the root screen's detail column as `.component(UUID)` from
/// either list (ADR-0014, ADR-0034): its fields, where it is, its wear or why it isn't known, each
/// measure's progress, its installations and its service records.
@Observable
public final class ComponentModel {
    /// What the screen shows.
    enum Content: Equatable {
        case loading
        case shown(Shown)
        /// Deleted, on this device or another: not an error (ADR-0014).
        case gone
        case failed(RepositoryError)
    }

    struct Shown: Equatable {
        let component: Component
        let place: Place
        /// The lifetime wear, the wear since the interval's start, each measure and the status.
        let wear: ComponentWear
        /// Newest first.
        let installations: [InstallationOnBike]
        /// Newest first.
        let serviceRecords: [ServiceRecord]
    }

    /// Where the component is (ADR-0034).
    enum Place: Equatable {
        /// On a bike, under its name shown: `nil` for a bike deleted since the component was read.
        case bike(BikeName?)
        case spare
        /// Since this time.
        case retired(Date)
    }

    /// An installation, under its bike's name shown (ADR-0026).
    struct InstallationOnBike: Equatable {
        let installation: Installation
        /// `nil` for a bike deleted since the component was read.
        let bike: BikeName?
    }

    private(set) var content = Content.loading

    let id: UUID
    let syncModel: SyncModel
    private let bikeRepository: any BikeRepository
    private let componentRepository: any ComponentRepository
    private let cache: any StravaCache
    private let now: () -> Date
    private let calendar: Calendar

    public init(
        id: UUID,
        bikeRepository: any BikeRepository,
        componentRepository: any ComponentRepository,
        cache: any StravaCache,
        syncModel: SyncModel,
        now: @escaping () -> Date,
        calendar: Calendar,
    ) {
        self.id = id
        self.bikeRepository = bikeRepository
        self.componentRepository = componentRepository
        self.cache = cache
        self.syncModel = syncModel
        self.now = now
        self.calendar = calendar
    }

    /// Reads the bikes and the cache for the wear and the bikes' names, and the components. The
    /// view calls it on appearing and whenever `syncModel.savedChanges` moves (ADR-0008).
    func load() async {
        do throws(RepositoryError) {
            let bikes = try await bikeRepository.bikes()
            let snapshot = try await cache.load()
            let histories = try await componentRepository.components()
            guard let history = histories.first(where: { $0.component.id == id }) else {
                content = .gone
                return
            }
            let date = now()
            let names = Dictionary(
                bikes.map { ($0.id, BikeDetails($0, snapshot: snapshot, now: date).name) },
                uniquingKeysWith: { first, _ in first },
            )
            content = .shown(Shown(
                component: history.component,
                place: Self.place(of: history, names: names),
                wear: ComponentWear(history, bikes: bikes, snapshot: snapshot, calendar: calendar, now: date),
                installations: history.installations.reversed().map {
                    InstallationOnBike(installation: $0, bike: names[$0.bikeID])
                },
                serviceRecords: history.serviceRecords.reversed(),
            ))
        } catch {
            content = .failed(error)
        }
    }

    private static func place(of history: ComponentHistory, names: [UUID: BikeName]) -> Place {
        if let retired = history.component.retired {
            return .retired(retired)
        }
        if let bikeID = history.bikeID {
            return .bike(names[bikeID])
        }
        return .spare
    }
}
