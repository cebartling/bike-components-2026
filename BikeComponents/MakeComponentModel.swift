import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The component screen's model factory, for the root screen's `.component(UUID)` route
/// (ADR-0010, ADR-0014, ADR-0034).
func makeComponentModelFactory(
    bikeRepository: any BikeRepository,
    componentRepository: any ComponentRepository,
    cache: any StravaCache,
    syncModel: SyncModel,
) -> (UUID) -> ComponentModel {
    { id in
        ComponentModel(
            id: id,
            bikeRepository: bikeRepository,
            componentRepository: componentRepository,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
            calendar: Calendar.autoupdatingCurrent,
        )
    }
}
