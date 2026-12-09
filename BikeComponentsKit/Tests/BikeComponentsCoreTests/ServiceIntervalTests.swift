import BikeComponentsCore
import Foundation
import Testing

private func kilometers(_ value: Double) -> Measurement<UnitLength> {
    Measurement(value: value, unit: .kilometers)
}

private func hours(_ value: Int64) -> Duration {
    .seconds(value * 3600)
}

struct `Service intervals` {
    @Test func `an interval needs a measure`() {
        #expect(ServiceInterval(distance: nil, rideTime: nil, months: nil) == nil)
    }

    @Test func `any one measure is enough`() throws {
        let distance = try #require(ServiceInterval(distance: kilometers(3000), rideTime: nil, months: nil))
        let rideTime = try #require(ServiceInterval(distance: nil, rideTime: hours(50), months: nil))
        let months = try #require(ServiceInterval(distance: nil, rideTime: nil, months: 12))

        #expect(distance.distance == kilometers(3000))
        #expect(rideTime.rideTime == hours(50))
        #expect(months.months == 12)
    }

    @Test func `every measure can be given`() throws {
        let interval = try #require(ServiceInterval(distance: kilometers(3000), rideTime: hours(50), months: 12))

        #expect(interval.distance == kilometers(3000))
        #expect(interval.rideTime == hours(50))
        #expect(interval.months == 12)
    }

    @Test(arguments: [kilometers(0), kilometers(-1)])
    func `a distance of zero or less is refused`(distance: Measurement<UnitLength>) {
        #expect(ServiceInterval(distance: distance, rideTime: hours(50), months: 12) == nil)
    }

    @Test func `a distance that isn't a finite number is refused`() {
        #expect(ServiceInterval(distance: kilometers(.nan), rideTime: hours(50), months: 12) == nil)
        #expect(ServiceInterval(distance: kilometers(.infinity), rideTime: hours(50), months: 12) == nil)
    }

    @Test(arguments: [Duration.zero, hours(-1)])
    func `a ride time of zero or less is refused`(rideTime: Duration) {
        #expect(ServiceInterval(distance: kilometers(3000), rideTime: rideTime, months: 12) == nil)
    }

    @Test(arguments: [0, -1])
    func `months of zero or less are refused`(months: Int) {
        #expect(ServiceInterval(distance: kilometers(3000), rideTime: hours(50), months: months) == nil)
    }

    @Test func `a distance keeps the unit typed`() throws {
        let interval = try #require(
            ServiceInterval(distance: Measurement(value: 1864, unit: .miles), rideTime: nil, months: nil),
        )

        #expect(interval.distance?.value == 1864)
        #expect(interval.distance?.unit == .miles)
    }
}
