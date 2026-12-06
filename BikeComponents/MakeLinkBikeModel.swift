import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The link sheet's model factory, for the sidebar's add button and an unlinked bike's screen
/// (ADR-0010, ADR-0014, ADR-0030).
func makeLinkBikeModelFactory(
    bikeRepository: any BikeRepository,
    cache: any StravaCache,
    syncModel: SyncModel,
) -> (LinkBikeModel.Target) -> LinkBikeModel {
    { target in
        LinkBikeModel(
            target: target,
            bikeRepository: bikeRepository,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
        )
    }
}
