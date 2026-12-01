import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)

/// A cache holding one bike and one ride, so a test can tell whether it was deleted.
private func filledCache(failures: [FakeStravaCache.Method: RepositoryError] = [:]) -> FakeStravaCache {
    var snapshot = StravaSnapshot.empty
    snapshot.saveBikes([.fixture(gearID: "b1")], seenBy: now)
    snapshot.saveRides([.fixture(id: "1", start: now)], seenBy: now, resumeBefore: now)
    return FakeStravaCache(snapshot: snapshot, failures: failures)
}

private func connection(
    hasTokens: Bool = true,
    failures: [FakeSourceConnection.Method: SourceError] = [:],
) -> FakeSourceConnection {
    FakeSourceConnection(status: hasTokens ? .connected : .notConnected, failures: failures)
}

private func disconnect(
    _ connection: FakeSourceConnection,
    _ cache: FakeStravaCache,
) async throws(DisconnectError) -> DisconnectOutcome {
    try await DisconnectStrava(connection: connection, cache: cache).run()
}

struct `Disconnecting Strava` {
    @Test func `a disconnect revokes, then deletes the cache and the tokens`() async throws {
        let connection = connection()
        let cache = filledCache()

        let outcome = try await disconnect(connection, cache)

        #expect(outcome == .revoked)
        #expect(connection.calls == [.revoke, .deleteTokens])
        #expect(!connection.hasTokens)
        #expect(cache.snapshot == .empty)
    }

    @Test(arguments: [
        SourceError.offline,
        .unavailable(detail: "POST /v1/bike-components/revoke: 502"),
        .rateLimited(resetsAt: now),
        .authorizationRejected,
        .unreadableResponse(detail: "RevokeResponse"),
    ])
    func `a failed revoke still deletes the cache and the tokens`(error: SourceError) async throws {
        let connection = connection(failures: [.revoke: error])
        let cache = filledCache()

        let outcome = try await disconnect(connection, cache)

        #expect(outcome == .revokeFailed(error))
        #expect(!connection.hasTokens)
        #expect(cache.snapshot == .empty)
    }

    @Test func `disconnecting again after it finished deletes what is left`() async throws {
        let connection = connection(hasTokens: false)
        let cache = filledCache()

        let outcome = try await disconnect(connection, cache)

        #expect(outcome == .revokeFailed(.notConnected))
        #expect(connection.calls == [.revoke, .deleteTokens])
        #expect(cache.snapshot == .empty)
    }

    @Test func `a cancelled revoke deletes nothing`() async throws {
        let connection = connection(failures: [.revoke: .cancelled])
        let cache = filledCache()

        await #expect(throws: DisconnectError.source(.cancelled)) {
            try await disconnect(connection, cache)
        }

        #expect(connection.hasTokens)
        #expect(cache.snapshot == filledCache().snapshot)
    }

    @Test func `a failed cache deletion keeps the tokens`() async throws {
        let failure = RepositoryError.storeFailed(detail: "NSCocoaErrorDomain 640")
        let connection = connection()

        await #expect(throws: DisconnectError.repository(failure)) {
            try await disconnect(connection, filledCache(failures: [.deleteAll: failure]))
        }

        #expect(connection.calls == [.revoke])
        #expect(connection.hasTokens)
    }

    @Test func `a failed token deletion is thrown after the cache is deleted`() async throws {
        let failure = SourceError.unavailable(detail: "Keychain delete: errSecInteractionNotAllowed (-25308)")
        let cache = filledCache()

        await #expect(throws: DisconnectError.source(failure)) {
            try await disconnect(connection(failures: [.deleteTokens: failure]), cache)
        }

        #expect(cache.snapshot == .empty)
    }

    @Test func `a cancelled token deletion keeps the tokens after the cache is deleted`() async throws {
        let connection = connection(failures: [.deleteTokens: .cancelled])
        let cache = filledCache()

        await #expect(throws: DisconnectError.source(.cancelled)) {
            try await disconnect(connection, cache)
        }

        #expect(connection.hasTokens)
        #expect(cache.snapshot == .empty)
    }
}
