import BikeComponentsCore
import Foundation

package extension StravaBike {
    /// A bike with plausible values; tests override only what they check.
    static func fixture(
        gearID: String = "b1000",
        name: String = "Gravel bike",
        brand: String? = "Example Bikes",
        model: String? = "Roam",
        frameTypeCode: Int? = 3,
        description: String? = nil,
        distance: Measurement<UnitLength> = Measurement(value: 1_234_567, unit: .meters),
        isPrimary: Bool = true,
    ) -> StravaBike {
        StravaBike(
            gearID: gearID,
            name: name,
            brand: brand,
            model: model,
            frameTypeCode: frameTypeCode,
            description: description,
            distance: distance,
            isPrimary: isPrimary,
        )
    }
}
