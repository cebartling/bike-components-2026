import Foundation
import Testing

/// Reads a fixture from `Fixtures/`: Strava's documented sample shapes with invented values (ADR-0024).
enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
}
