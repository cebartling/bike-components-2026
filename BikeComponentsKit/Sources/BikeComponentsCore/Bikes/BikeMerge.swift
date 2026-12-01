import Foundation

/// Bikes that share a Strava gear ID, merged into one (ADR-0009).
public struct BikeMerge: Sendable, Equatable {
    /// The bike that is kept, with its own fields as they are.
    package let winner: UUID
    /// The bikes whose app-owned data moves to the winner before they are deleted.
    package let losers: [UUID]

    package init(winner: UUID, losers: [UUID]) {
        self.winner = winner
        self.losers = losers
    }

    /// One merge per gear ID that more than one bike holds, ordered by winner. The winner is
    /// the smallest `UUID`, so every device picks the same one and two devices reconciling at
    /// once converge. Bikes without a gear ID never match, and a `UUID` listed twice is one
    /// bike, so a winner is never among its own losers.
    package static func merges(in bikes: [Bike]) -> [BikeMerge] {
        let byGearID = Dictionary(grouping: bikes.filter { $0.gearID != nil }, by: \.gearID)
        return byGearID.values
            .compactMap { duplicates in
                let ids = Set(duplicates.map(\.id)).sorted()
                guard ids.count > 1 else { return nil }
                return BikeMerge(winner: ids[0], losers: Array(ids.dropFirst()))
            }
            .sorted { $0.winner < $1.winner }
    }
}
