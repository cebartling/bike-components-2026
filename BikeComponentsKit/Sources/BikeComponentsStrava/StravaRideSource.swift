import BikeComponentsCore
import Foundation

/// The athlete's activities, one page of `GET /athlete/activities` at a time (ADR-0025). Every
/// sport type is returned: Core keeps the rides.
struct StravaRideSource: RideSource {
    let tokens: TokenStore
    let client: StravaClient

    func activities(before: Date?, pageSize: Int) async throws(SourceError) -> [StravaActivity] {
        try await client.get(
            [SummaryActivity].self,
            from: .activities(before: before, perPage: pageSize),
            tokens: tokens,
        ).map(\.activity)
    }
}
