import Foundation

/// A component's wear: the distance and moving time of the rides counted for it (ADR-0034).
/// Computed when shown, never stored (ADR-0024).
package struct Wear: Sendable, Equatable {
    package let distance: Measurement<UnitLength>
    package let movingTime: Duration

    package static let zero = Wear(distance: Measurement(value: 0, unit: .meters), movingTime: .zero)

    package init(distance: Measurement<UnitLength>, movingTime: Duration) {
        self.distance = distance
        self.movingTime = movingTime
    }
}

/// Why a component's wear isn't known (ADR-0034). Views word each case.
package enum MissingWear: Sendable, Equatable {
    /// One of the installations counted is on a bike with no gear ID, so its rides can't be
    /// found, and counting none would make the wear too low.
    case unlinked
    /// No cached data is shown: no sync has completed in the last 48 hours (ADR-0024).
    case notSynced
}

/// A component's wear over a time, or why it isn't known (ADR-0034).
package enum WearTotal: Sendable, Equatable {
    case known(Wear)
    case unknown(MissingWear)
}

package extension WearTotal {
    /// The wear of the rides cached in `snapshot` that start inside one of `history`'s
    /// installations from `since` on (`nil`: over every installation), on that bike's current
    /// gear ID in `bikes`. An open installation runs to `now`.
    ///
    /// Only the installations holding time from `since` on decide whether it is known. With none,
    /// the wear is zero, synced or not. Otherwise it is unknown as `unlinked` when one is on a
    /// bike with no gear ID, or on a bike not among `bikes` (deleted since the history was read),
    /// else as `notSynced` while cached data isn't shown. A bike whose gear ID isn't among
    /// Strava's bikes still counts its rides (ADR-0030).
    init(_ history: ComponentHistory, since: Date?, bikes: [Bike], snapshot: StravaSnapshot, now: Date) {
        var windows: [RideWindow] = []
        for installation in history.installations {
            let start = since.map { max($0, installation.start) } ?? installation.start
            let end = installation.end ?? now
            guard start < end else { continue }
            guard let gearID = bikes.first(where: { $0.id == installation.bikeID })?.gearID else {
                self = .unknown(.unlinked)
                return
            }
            windows.append(RideWindow(gearID: gearID, start: start, end: end))
        }
        guard !windows.isEmpty else {
            self = .known(.zero)
            return
        }
        guard SyncPolicy.showsCachedData(lastCompletedSync: snapshot.state.lastCompletedSync, now: now) else {
            self = .unknown(.notSynced)
            return
        }
        // Trainer rides wear the drivetrain only. The installations as Core reads them don't
        // overlap, so a ride is in one window at most and counts once.
        let countsTrainerRides = history.component.kind.isDrivetrain
        let counted = snapshot.rides.values.map(\.value).filter { ride in
            let onTrainer = ride.isTrainer || ride.sportType == "VirtualRide"
            return (countsTrainerRides || !onTrainer) && windows.contains { $0.holds(ride) }
        }
        self = .known(Wear(
            distance: counted.reduce(Wear.zero.distance) { $0 + $1.distance },
            movingTime: counted.reduce(Wear.zero.movingTime) { $0 + $1.movingTime },
        ))
    }
}

/// Where an installation counts rides: those on `gearID` starting from `start` until `end`.
private struct RideWindow {
    let gearID: String
    let start: Date
    let end: Date

    func holds(_ ride: StravaActivity) -> Bool {
        ride.gearID == gearID && start <= ride.start && ride.start < end
    }
}
