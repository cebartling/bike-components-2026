import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation

// Bikes, rides and a cache for the wear and status tests, with the component history's fixed
// time. Static members, so they don't clash with other files' private helpers of the same names.

extension Bike {
    static let linkedA = Bike(id: .bikeA, gearID: "b1", name: nil)
    static let linkedB = Bike(id: .bikeB, gearID: "b2", name: nil)
    static let unlinkedB = Bike(id: .bikeB, gearID: nil, name: nil)
}

extension StravaActivity {
    /// A ride numbered so its ID is unique, of 20 km and an hour unless a test says otherwise.
    static func ride(
        _ number: Int,
        on gearID: String? = "b1",
        at start: Date,
        kilometers: Double = 20,
        hours: Int64 = 1,
        sportType: String = "Ride",
        isTrainer: Bool = false,
    ) -> StravaActivity {
        .fixture(
            id: String(number),
            sportType: sportType,
            isTrainer: isTrainer,
            gearID: gearID,
            start: start,
            distance: Measurement(value: kilometers, unit: .kilometers),
            movingTime: .seconds(hours * 3600),
        )
    }
}

extension StravaSnapshot {
    /// The cache holding `rides` and Strava's bikes `stravaBikes`, its last sync completed
    /// `hoursAgo` before `historyNow`, or never when `nil`.
    static func synced(
        hoursAgo: Double?,
        _ rides: [StravaActivity] = [],
        stravaBikes: [String] = ["b1", "b2"],
    ) -> StravaSnapshot {
        let synced = hoursAgo.map { Date.historyNow.addingTimeInterval(-$0 * 3600) }
        let seenBy = synced ?? .daysAgo(3)
        return StravaSnapshot(
            bikes: Dictionary(uniqueKeysWithValues: stravaBikes.map {
                ($0, .init(value: .fixture(gearID: $0), seenBy: seenBy))
            }),
            rides: Dictionary(uniqueKeysWithValues: rides.map { ($0.id, .init(value: $0, seenBy: seenBy)) }),
            state: SyncState(lastCompletedSync: synced, inProgress: nil),
        )
    }
}

extension WearTotal {
    /// The wear of `count` rides of 20 km and an hour each.
    static func rides(_ count: Int) -> WearTotal {
        .known(Wear(
            distance: Measurement(value: 20 * Double(count), unit: .kilometers),
            movingTime: .seconds(3600 * Int64(count)),
        ))
    }
}

extension Calendar {
    /// The Gregorian calendar in UTC, so the months of an interval don't depend on the machine.
    static let gregorianUTC: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
}
