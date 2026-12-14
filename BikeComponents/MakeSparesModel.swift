import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The Spares & retired screen's model factory, for the root screen's detail column, with the
/// add-component sheet's for a spare (ADR-0010, ADR-0014, ADR-0034).
func makeSparesModelFactory(
    bikeRepository: any BikeRepository,
    componentRepository: any ComponentRepository,
    cache: any StravaCache,
    syncModel: SyncModel,
) -> () -> SparesModel {
    let makeAddComponentModel = makeAddComponentModelFactory(componentRepository: componentRepository)
    return {
        SparesModel(
            bikeRepository: bikeRepository,
            componentRepository: componentRepository,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
            calendar: Calendar.autoupdatingCurrent,
            makeAddComponentModel: makeAddComponentModel,
        )
    }
}
