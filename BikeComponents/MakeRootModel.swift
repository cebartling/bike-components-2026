import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The root screen's model factory, with the bike and Strava screens' factories for its detail
/// column (ADR-0010, ADR-0014).
func makeRootModelFactory(
    bikeRepository: any BikeRepository,
    cache: any StravaCache,
    syncModel: SyncModel,
    makeBikeModel: @escaping (UUID) -> BikeModel,
    makeStravaModel: @escaping () -> StravaModel,
) -> () -> RootModel {
    {
        RootModel(
            bikeRepository: bikeRepository,
            cache: cache,
            syncModel: syncModel,
            now: { Date.now },
            makeBikeModel: makeBikeModel,
            makeStravaModel: makeStravaModel,
        )
    }
}
