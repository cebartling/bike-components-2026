import BikeComponentsCore
import BikeComponentsUI
import Foundation

/// The add-component sheet's model factory, for the bike screen (ADR-0010, ADR-0014, ADR-0034).
func makeAddComponentModelFactory(componentRepository: any ComponentRepository) -> (UUID) -> AddComponentModel {
    { bikeID in
        AddComponentModel(bikeID: bikeID, componentRepository: componentRepository, now: { Date.now })
    }
}
