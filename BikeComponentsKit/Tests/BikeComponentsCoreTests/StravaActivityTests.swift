import BikeComponentsCore
import BikeComponentsTestSupport
import Testing

struct `Cycling activities` {
    @Test(arguments: [
        "Ride", "MountainBikeRide", "GravelRide", "EBikeRide",
        "EMountainBikeRide", "VirtualRide", "Velomobile", "Handcycle",
    ])
    func `a cycling sport type is a ride`(sportType: String) {
        #expect(StravaActivity.fixture(sportType: sportType).isRide)
    }

    @Test(arguments: ["Run", "Swim", "Walk", "Hike", "WeightTraining", "Workout", "ASportStravaAddsLater", ""])
    func `any other sport type is not a ride`(sportType: String) {
        #expect(!StravaActivity.fixture(sportType: sportType).isRide)
    }

    @Test func `an activity with no sport type is not a ride`() {
        #expect(!StravaActivity.fixture(sportType: nil).isRide)
    }

    @Test func `a ride with no gear is still a ride`() {
        #expect(StravaActivity.fixture(sportType: "Ride", gearID: nil).isRide)
    }
}
