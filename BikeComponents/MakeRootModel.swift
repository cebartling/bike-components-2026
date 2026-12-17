import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The root screen's model factory, with the bike, Spares & retired and Strava screens' factories
/// for its detail column, the component screen's for its pushed route, and the link sheet's,
/// shared by the sidebar's add button and the bike screen (ADR-0010, ADR-0014).
func makeRootModelFactory(
    bikeRepository: any BikeRepository,
    componentRepository: any ComponentRepository,
    cache: any StravaCache,
    syncModel: SyncModel,
    makeStravaModel: @escaping () -> StravaModel,
) -> () -> RootModel {
    let makeLinkBikeModel = makeLinkBikeModelFactory(bikeRepository: bikeRepository, cache: cache, syncModel: syncModel)
    let makeBikeModel = makeBikeModelFactory(
        bikeRepository: bikeRepository,
        componentRepository: componentRepository,
        cache: cache,
        syncModel: syncModel,
        makeLinkBikeModel: makeLinkBikeModel,
    )
    let makeSparesModel = makeSparesModelFactory(
        bikeRepository: bikeRepository,
        componentRepository: componentRepository,
        cache: cache,
        syncModel: syncModel,
    )
    let makeComponentModel = makeComponentModelFactory(
        bikeRepository: bikeRepository,
        componentRepository: componentRepository,
        cache: cache,
        syncModel: syncModel,
    )
    return {
        RootModel(
            bikeRepository: bikeRepository,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
            makeBikeModel: makeBikeModel,
            makeSparesModel: makeSparesModel,
            makeStravaModel: makeStravaModel,
            makeLinkBikeModel: makeLinkBikeModel,
            makeComponentModel: makeComponentModel,
        )
    }
}
