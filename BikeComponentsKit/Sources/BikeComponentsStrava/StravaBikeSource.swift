import BikeComponentsCore

/// The athlete's bikes: `GET /athlete`, then `GET /gear/{id}` for each bike (ADR-0025).
struct StravaBikeSource: BikeSource {
    let tokens: TokenStore
    let client: StravaClient

    /// Requests the gear one bike at a time, so a failure or a cancellation stops the rest.
    func bikes() async throws(SourceError) -> [StravaBike] {
        let athlete = try await client.get(AthleteResponse.self, from: .athlete, tokens: tokens)
        var bikes: [StravaBike] = []
        for summary in athlete.bikes {
            let details = try await client.get(DetailedGear.self, from: .gear(id: summary.id), tokens: tokens)
            bikes.append(summary.bike(details: details))
        }
        return bikes
    }
}
