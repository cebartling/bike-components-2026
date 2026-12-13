import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The bike screen's model factory, for the root screen's detail column, with the link sheet's
/// for an unlinked bike and the add-component sheet's (ADR-0010, ADR-0014, ADR-0034).
func makeBikeModelFactory(
    bikeRepository: any BikeRepository,
    componentRepository: any ComponentRepository,
    cache: any StravaCache,
    syncModel: SyncModel,
    makeLinkBikeModel: @escaping (LinkBikeModel.Target) -> LinkBikeModel,
) -> (UUID) -> BikeModel {
    let makeAddComponentModel = makeAddComponentModelFactory(componentRepository: componentRepository)
    return { id in
        BikeModel(
            id: id,
            bikeRepository: bikeRepository,
            componentRepository: componentRepository,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
            calendar: Calendar.autoupdatingCurrent,
            makeLinkBikeModel: makeLinkBikeModel,
            makeAddComponentModel: makeAddComponentModel,
        )
    }
}
