import BikeComponentsCore
@testable import BikeComponentsPersistence
import BikeComponentsTestSupport
import Foundation
import Testing

/// Fractional seconds, so a date that loses precision in the file fails the tests:
/// `completeSync` compares `seenBy` with the sync's start exactly.
private let firstSync = Date(timeIntervalSince1970: 1_777_723_650.123_456)
private let secondSync = firstSync.addingTimeInterval(86400.25)

/// Which `StravaCache` a test builds: the fake must behave like the file (ADR-0012).
enum CacheImplementation: CaseIterable, CustomTestStringConvertible {
    case fake, file

    var testDescription: String {
        switch self {
        case .fake: "fake"
        case .file: "file"
        }
    }

    func make(in directory: URL) -> any StravaCache {
        switch self {
        case .fake: FakeStravaCache(snapshot: .empty, failures: [:])
        case .file: StravaCacheFile(url: directory.appending(path: "StravaCache.json"))
        }
    }
}

/// The empty snapshot after `change`: what the cache must load after the same calls.
private func expected(_ change: (inout StravaSnapshot) -> Void) -> StravaSnapshot {
    var snapshot = StravaSnapshot.empty
    change(&snapshot)
    return snapshot
}

struct `Strava cache` {
    @Test(arguments: CacheImplementation.allCases)
    func `a new cache is empty`(implementation: CacheImplementation) async throws {
        try await withTemporaryDirectory { directory in
            let loaded = try await implementation.make(in: directory).load()

            #expect(loaded == .empty)
        }
    }

    @Test(arguments: CacheImplementation.allCases)
    func `saved bikes and rides load back with the sync in progress`(implementation: CacheImplementation) async throws {
        try await withTemporaryDirectory { directory in
            let cache = implementation.make(in: directory)
            // Every stored field holds a value other than its fixture default in at least one item.
            let bikes: [StravaBike] = [
                .fixture(gearID: "b1", description: "Invented notes"),
                .fixture(gearID: "b2", brand: nil, model: nil, frameTypeCode: nil, isPrimary: false),
            ]
            let rides: [StravaActivity] = [
                .fixture(id: "1", sportType: nil, gearID: nil, timeZoneIdentifier: nil),
                .fixture(
                    id: "2",
                    isTrainer: true,
                    movingTime: .milliseconds(4_500_250),
                    elapsedTime: .seconds(4800),
                    elevationGain: Measurement(value: 312.5, unit: .meters),
                ),
            ]

            try await cache.saveBikes(bikes, seenBy: firstSync)
            try await cache.saveRides(rides, seenBy: firstSync, resumeBefore: firstSync.addingTimeInterval(-0.5))

            #expect(try await cache.load() == expected {
                $0.saveBikes(bikes, seenBy: firstSync)
                $0.saveRides(rides, seenBy: firstSync, resumeBefore: firstSync.addingTimeInterval(-0.5))
            })
        }
    }

    @Test(arguments: CacheImplementation.allCases)
    func `a completed sync removes what it didn't save`(implementation: CacheImplementation) async throws {
        try await withTemporaryDirectory { directory in
            let cache = implementation.make(in: directory)
            let resume = firstSync.addingTimeInterval(-60)

            try await cache.saveBikes([.fixture(gearID: "b1"), .fixture(gearID: "b2")], seenBy: firstSync)
            try await cache.saveRides([.fixture(id: "1"), .fixture(id: "2")], seenBy: firstSync, resumeBefore: resume)
            try await cache.completeSync(startedAt: firstSync)
            try await cache.saveBikes([.fixture(gearID: "b1")], seenBy: secondSync)
            try await cache.saveRides([.fixture(id: "2")], seenBy: secondSync, resumeBefore: resume)
            try await cache.completeSync(startedAt: secondSync)

            #expect(try await cache.load() == expected {
                $0.saveBikes([.fixture(gearID: "b1")], seenBy: secondSync)
                $0.saveRides([.fixture(id: "2")], seenBy: secondSync, resumeBefore: resume)
                $0.completeSync(startedAt: secondSync)
            })
        }
    }

    @Test(arguments: CacheImplementation.allCases)
    func `a purge removes what no sync saved since the cutoff`(implementation: CacheImplementation) async throws {
        try await withTemporaryDirectory { directory in
            let cache = implementation.make(in: directory)

            try await cache.saveBikes([.fixture(gearID: "b1")], seenBy: firstSync)
            try await cache.completeSync(startedAt: firstSync)
            try await cache.purge(olderThan: firstSync.addingTimeInterval(0.001))

            #expect(try await cache.load() == expected {
                $0.saveBikes([.fixture(gearID: "b1")], seenBy: firstSync)
                $0.completeSync(startedAt: firstSync)
                $0.purge(olderThan: firstSync.addingTimeInterval(0.001))
            })
        }
    }

    @Test(arguments: CacheImplementation.allCases)
    func `deleting everything empties the cache, again and again`(implementation: CacheImplementation) async throws {
        try await withTemporaryDirectory { directory in
            let cache = implementation.make(in: directory)
            try await cache.saveBikes([.fixture(gearID: "b1")], seenBy: firstSync)

            try await cache.deleteAll()
            try await cache.deleteAll()

            #expect(try await cache.load() == .empty)
        }
    }
}
