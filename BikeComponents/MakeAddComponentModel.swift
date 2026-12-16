import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The add-component sheet's model factory, for the bike screen and the Spares & retired screen
/// (ADR-0010, ADR-0014, ADR-0034).
func makeAddComponentModelFactory(
    componentRepository: any ComponentRepository,
) -> (AddComponentModel.Target) -> AddComponentModel {
    { target in
        AddComponentModel(target: target, componentRepository: componentRepository, now: { Date.now })
    }
}
