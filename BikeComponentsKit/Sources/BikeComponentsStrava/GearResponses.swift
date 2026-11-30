import BikeComponentsCore
import Foundation

/// `GET /athlete`. Only its bikes are read (ADR-0025).
struct AthleteResponse: Decodable {
    let bikes: [SummaryGear]

    enum CodingKeys: String, CodingKey {
        case bikes
    }
}

/// One of the athlete's bikes in `GET /athlete`.
struct SummaryGear: Decodable {
    let id: String
    let name: String
    let primary: Bool
    /// Meters.
    let distance: Double

    enum CodingKeys: String, CodingKey {
        case id, name, primary, distance
    }

    /// The bike, with its name, primary flag and distance from the athlete and the rest from
    /// `GET /gear/{id}`, whose documented sample has no `name`.
    func bike(details: DetailedGear) -> StravaBike {
        StravaBike(
            gearID: id,
            name: name,
            brand: details.brandName,
            model: details.modelName,
            frameTypeCode: details.frameType,
            description: details.description,
            distance: Measurement(value: distance, unit: .meters),
            isPrimary: primary,
        )
    }
}

/// `GET /gear/{id}`. Only the fields the athlete's bikes don't carry are read.
struct DetailedGear: Decodable {
    let brandName: String?
    let modelName: String?
    let frameType: Int?
    let description: String?

    enum CodingKeys: String, CodingKey {
        case brandName = "brand_name"
        case modelName = "model_name"
        case frameType = "frame_type"
        case description
    }
}
