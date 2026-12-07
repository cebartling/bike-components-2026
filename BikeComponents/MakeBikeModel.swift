import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The bike screen's model factory, for the root screen's detail column, with the link sheet's
/// for an unlinked bike (ADR-0010, ADR-0014).
func makeBikeModelFactory(
    bikeRepository: any BikeRepository,
    cache: any StravaCache,
    syncModel: SyncModel,
    makeLinkBikeModel: @escaping (LinkBikeModel.Target) -> LinkBikeModel,
) -> (UUID) -> BikeModel {
    { id in
        BikeModel(
            id: id,
            bikeRepository: bikeRepository,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
            makeLinkBikeModel: makeLinkBikeModel,
        )
    }
}
