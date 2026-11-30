import BikeComponentsCore
@testable import BikeComponentsStrava
import Foundation
import Testing

struct `Bike mapping` {
    @Test func `the athlete's bikes are read, and its shoes ignored`() throws {
        let athlete = try decodeResponse(AthleteResponse.self, from: Fixture.data("athlete"))

        #expect(athlete.bikes.map(\.id) == ["b11111111", "b22222222"])
    }

    @Test func `a bike's name, primary flag and distance come from the athlete, the rest from the gear`() throws {
        let athlete = try decodeResponse(AthleteResponse.self, from: Fixture.data("athlete"))
        let details = try decodeResponse(DetailedGear.self, from: Fixture.data("gear"))
        let summary = try #require(athlete.bikes.first)

        let bike = summary.bike(details: details)

        #expect(bike == StravaBike(
            gearID: "b11111111",
            name: "Gravel Machine",
            brand: "Invented Cycles",
            model: "Gravelator",
            frameTypeCode: 3,
            description: "Made-up bike for tests.",
            distance: Measurement(value: 12345.6, unit: .meters),
            isPrimary: true,
        ))
    }

    @Test func `gear with null details maps them to nil`() throws {
        let athlete = try decodeResponse(AthleteResponse.self, from: Fixture.data("athlete"))
        let details = try decodeResponse(DetailedGear.self, from: Fixture.data("gear-without-details"))
        let summary = try #require(athlete.bikes.last)

        let bike = summary.bike(details: details)

        #expect(bike.brand == nil)
        #expect(bike.model == nil)
        #expect(bike.frameTypeCode == nil)
        #expect(bike.description == nil)
        #expect(bike.isPrimary == false)
        #expect(bike.distance == Measurement(value: 0, unit: .meters))
    }

    @Test func `gear that omits its detail keys maps them to nil`() throws {
        let athlete = try decodeResponse(AthleteResponse.self, from: Fixture.data("athlete"))
        let details = try decodeResponse(DetailedGear.self, from: Data(#"{"id": "b11111111", "distance": 0}"#.utf8))
        let summary = try #require(athlete.bikes.first)

        let bike = summary.bike(details: details)

        #expect(bike.brand == nil)
        #expect(bike.model == nil)
        #expect(bike.frameTypeCode == nil)
        #expect(bike.description == nil)
    }
}
