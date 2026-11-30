import BikeComponentsCore
import Foundation

/// The cache file's contents: Core's `StravaSnapshot` as plain values (ADR-0024).
///
/// The cache has no migrations: a file whose `version` isn't `currentVersion` is deleted and
/// refilled by the next sync. Raise `currentVersion` whenever a stored field changes. Dates use
/// `JSONEncoder`'s default, which keeps every bit, because `completeSync` compares them exactly.
struct CacheFile: Codable {
    static let currentVersion = 1

    struct Bike: Codable {
        let gearID: String
        let name: String
        let brand: String?
        let model: String?
        let frameTypeCode: Int?
        let description: String?
        let meters: Double
        let isPrimary: Bool
        let seenBy: Date
    }

    struct Ride: Codable {
        let id: String
        let name: String
        let sportType: String?
        let isTrainer: Bool
        let gearID: String?
        let start: Date
        let timeZoneIdentifier: String?
        let meters: Double
        let movingTime: Duration
        let elapsedTime: Duration
        let elevationGainMeters: Double
        let seenBy: Date
    }

    struct InProgress: Codable {
        let startedAt: Date
        let resumeBefore: Date?
    }

    let version: Int
    let bikes: [Bike]
    let rides: [Ride]
    let lastCompletedSync: Date?
    let inProgress: InProgress?
}

/// Just the version, read before the rest so a file of another version is told apart from a
/// damaged one.
struct CacheFileHeader: Decodable {
    let version: Int
}

extension CacheFile {
    init(_ snapshot: StravaSnapshot) {
        version = Self.currentVersion
        bikes = snapshot.bikes.values.map { cached in
            let bike = cached.value
            return Bike(
                gearID: bike.gearID,
                name: bike.name,
                brand: bike.brand,
                model: bike.model,
                frameTypeCode: bike.frameTypeCode,
                description: bike.description,
                meters: bike.distance.converted(to: .meters).value,
                isPrimary: bike.isPrimary,
                seenBy: cached.seenBy,
            )
        }
        rides = snapshot.rides.values.map { cached in
            let ride = cached.value
            return Ride(
                id: ride.id,
                name: ride.name,
                sportType: ride.sportType,
                isTrainer: ride.isTrainer,
                gearID: ride.gearID,
                start: ride.start,
                timeZoneIdentifier: ride.timeZoneIdentifier,
                meters: ride.distance.converted(to: .meters).value,
                movingTime: ride.movingTime,
                elapsedTime: ride.elapsedTime,
                elevationGainMeters: ride.elevationGain.converted(to: .meters).value,
                seenBy: cached.seenBy,
            )
        }
        lastCompletedSync = snapshot.state.lastCompletedSync
        inProgress = snapshot.state.inProgress.map {
            InProgress(startedAt: $0.startedAt, resumeBefore: $0.resumeBefore)
        }
    }

    var snapshot: StravaSnapshot {
        StravaSnapshot(
            bikes: Dictionary(bikes.map { bike in
                let value = StravaBike(
                    gearID: bike.gearID,
                    name: bike.name,
                    brand: bike.brand,
                    model: bike.model,
                    frameTypeCode: bike.frameTypeCode,
                    description: bike.description,
                    distance: Measurement(value: bike.meters, unit: .meters),
                    isPrimary: bike.isPrimary,
                )
                return (bike.gearID, .init(value: value, seenBy: bike.seenBy))
            }, uniquingKeysWith: { _, last in last }),
            rides: Dictionary(rides.map { ride in
                let value = StravaActivity(
                    id: ride.id,
                    name: ride.name,
                    sportType: ride.sportType,
                    isTrainer: ride.isTrainer,
                    gearID: ride.gearID,
                    start: ride.start,
                    timeZoneIdentifier: ride.timeZoneIdentifier,
                    distance: Measurement(value: ride.meters, unit: .meters),
                    movingTime: ride.movingTime,
                    elapsedTime: ride.elapsedTime,
                    elevationGain: Measurement(value: ride.elevationGainMeters, unit: .meters),
                )
                return (ride.id, .init(value: value, seenBy: ride.seenBy))
            }, uniquingKeysWith: { _, last in last }),
            state: SyncState(
                lastCompletedSync: lastCompletedSync,
                inProgress: inProgress.map {
                    SyncState.InProgress(startedAt: $0.startedAt, resumeBefore: $0.resumeBefore)
                },
            ),
        )
    }
}
