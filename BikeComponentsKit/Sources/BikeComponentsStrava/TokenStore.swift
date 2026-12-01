import BikeComponentsCore
import Foundation
import os

/// Owns the stored Strava tokens and refreshes them through the broker (ADR-0011, ADR-0025).
/// Only one refresh runs at a time: concurrent callers join it.
actor TokenStore {
    /// Strava issues a new access token only when the current one expires within an hour.
    private static let refreshWithin: TimeInterval = 3600

    private let keychain: any TokenKeychain
    private let client: StravaClient
    private let now: @Sendable () -> Date

    /// The refresh in progress, which concurrent callers join. ADR-0005's adapter exception: an
    /// unstructured task, so a caller's cancellation never cancels it and rotated tokens are
    /// always saved (ADR-0011). It ends with its one request, so it is never cancelled.
    private var refreshTask: Task<Result<StoredTokens, SourceError>, Never>?
    /// Tokens whose Keychain write failed. Strava has already invalidated the stored refresh
    /// token, so these are used, and written again on each access until a write succeeds.
    private var unsaved: StoredTokens?

    init(keychain: any TokenKeychain, client: StravaClient, now: @escaping @Sendable () -> Date) {
        self.keychain = keychain
        self.client = client
        self.now = now
    }

    /// An access token for a request, refreshed first when it expires within an hour.
    func accessToken() async throws(SourceError) -> String {
        if let refreshTask {
            return try await refreshTask.value.get().accessToken
        }
        let tokens = try usableTokens()
        guard tokens.expiresAt.timeIntervalSince(now()) <= Self.refreshWithin else {
            return tokens.accessToken
        }
        return try await refresh(tokens).accessToken
    }

    /// An access token to retry a request that Strava answered `401` with `failed`: refreshed
    /// only if `failed` is still the stored token, else the newer one (ADR-0011).
    func tokenAfterUnauthorized(_ failed: String) async throws(SourceError) -> String {
        if let refreshTask {
            return try await refreshTask.value.get().accessToken
        }
        let tokens = try usableTokens()
        guard tokens.accessToken == failed else {
            return tokens.accessToken
        }
        return try await refresh(tokens).accessToken
    }

    /// Strava's API answered `401` to `accessToken` after a refresh and retry: marks the stored
    /// tokens rejected, unless a refresh has replaced them since (ADR-0025).
    func reject(_ accessToken: String) {
        // A failed read was logged where it was mapped; the request is rejected either way.
        guard refreshTask == nil, var tokens = try? storedTokens(), tokens.accessToken == accessToken else {
            return
        }
        tokens.rejected = true
        save(tokens)
    }

    /// The refresh token to revoke the authorization with: the latest one, after any refresh in
    /// progress, even when Strava refused the tokens (ADR-0025). A refresh that starts after this
    /// returns isn't waited for: `StravaConnection.revoke()` relies on no request running beside
    /// a disconnect.
    func refreshTokenForRevoke() async throws(SourceError) -> String {
        await refreshFinished()
        if Task.isCancelled {
            let template = BrokerEndpoint.revoke(token: "").template
            Logger.strava.info("\(template, privacy: .public): cancelled before reading the tokens")
            throw .cancelled
        }
        return try storedTokens().refreshToken
    }

    /// Deletes the tokens, in memory and in the Keychain. Waits for any refresh in progress
    /// first, so it can't write them back. Deleting tokens that aren't stored succeeds.
    func deleteTokens() async throws(SourceError) {
        await refreshFinished()
        if Task.isCancelled {
            Logger.strava.info("Keychain delete: cancelled, the tokens are kept")
            throw .cancelled
        }
        do {
            try keychain.delete()
        } catch {
            Logger.strava.error("\(error.cause, privacy: .public): unavailable")
            throw .unavailable(detail: error.cause)
        }
        unsaved = nil
        Logger.strava.notice("Strava tokens deleted")
    }

    /// Replaces the stored tokens, unsaved ones included, with a new connection's (ADR-0025).
    /// Waits for any refresh in progress first, so it can't write the old tokens back. Saves even
    /// when the caller is cancelled: the code is spent. A failed write is `unavailable` (`cancelled`
    /// when the caller is, ADR-0011) and leaves the stored tokens as they were.
    func replaceTokens(with new: StoredTokens) async throws(SourceError) {
        await refreshFinished()
        do {
            try keychain.write(new.encoded())
        } catch {
            let cause = Self.writeCause(error)
            if Task.isCancelled {
                Logger.strava.info("\(cause, privacy: .public): cancelled, the new tokens aren't saved")
                throw .cancelled
            }
            Logger.strava.error("\(cause, privacy: .public): unavailable, the new tokens aren't saved")
            throw .unavailable(detail: cause)
        }
        unsaved = nil
    }

    /// Whether this device is connected, from the stored tokens (ADR-0025). Tokens the Keychain
    /// can't read count as connected: the next request reports why, and Disconnect stays offered.
    /// Logs nothing: it is no failure, and a request reports an unreadable item once (ADR-0016).
    func status() -> ConnectionStatus {
        switch readStoredTokens() {
        case let .tokens(tokens):
            tokens.rejected ? .needsReconnect : .connected
        case .none:
            .notConnected
        case .unreadable:
            .connected
        }
    }

    private func refreshFinished() async {
        while let refreshTask {
            _ = await refreshTask.value
        }
    }

    private func refresh(_ tokens: StoredTokens) async throws(SourceError) -> StoredTokens {
        let task = Task { await self.performRefresh(tokens) }
        refreshTask = task
        return try await task.value.get()
    }

    /// Saves the rotated tokens before any caller gets them. A refused refresh marks the tokens
    /// rejected; any other failure leaves them as they were (ADR-0025).
    private func performRefresh(_ tokens: StoredTokens) async -> Result<StoredTokens, SourceError> {
        defer { refreshTask = nil }
        do {
            let response = try await client.refresh(refreshToken: tokens.refreshToken)
            let refreshed = StoredTokens(
                accessToken: response.accessToken,
                refreshToken: response.refreshToken,
                expiresAt: Date(timeIntervalSince1970: TimeInterval(response.expiresAt)),
                scopes: tokens.scopes,
                rejected: false,
            )
            save(refreshed)
            Logger.strava.notice("Strava tokens refreshed; they expire at \(refreshed.expiresAt, privacy: .public)")
            return .success(refreshed)
        } catch .authorizationRejected {
            // The client logged the refusal where it mapped it.
            var rejected = tokens
            rejected.rejected = true
            save(rejected)
            return .failure(.authorizationRejected)
        } catch {
            return .failure(error)
        }
    }

    /// The stored tokens, unless Strava refused them.
    private func usableTokens() throws(SourceError) -> StoredTokens {
        let tokens = try storedTokens()
        if tokens.rejected {
            Logger.strava.error("Strava tokens: authorizationRejected, refused earlier")
            throw .authorizationRejected
        }
        return tokens
    }

    /// The unsaved tokens, written again first, or else the Keychain item's. Logs the failure
    /// where it maps it (ADR-0016).
    private func storedTokens() throws(SourceError) -> StoredTokens {
        switch readStoredTokens() {
        case let .tokens(tokens):
            tokens
        case .none:
            Logger.strava.notice("Strava tokens: notConnected, no Keychain item")
            throw .notConnected
        case let .unreadable(cause):
            Logger.strava.error("\(cause, privacy: .public): unavailable")
            throw .unavailable(detail: cause)
        }
    }

    /// What reading the stored tokens found, before anything is logged or thrown.
    private enum StoredRead {
        case tokens(StoredTokens)
        case none
        /// `cause` names the operation and why, like `Keychain read: errSecInteractionNotAllowed (-25308)`.
        case unreadable(cause: String)
    }

    private func readStoredTokens() -> StoredRead {
        if let unsaved {
            save(unsaved)
            return .tokens(unsaved)
        }
        let data: Data?
        do {
            data = try keychain.read()
        } catch {
            return .unreadable(cause: error.cause)
        }
        guard let data else {
            return .none
        }
        do {
            return try .tokens(StoredTokens(decoding: data))
        } catch {
            return .unreadable(cause: "Keychain read: the item doesn't decode")
        }
    }

    /// Writes `tokens` to the Keychain. A failed write keeps them in `unsaved`, and is logged
    /// once, when it first fails (ADR-0025).
    private func save(_ tokens: StoredTokens) {
        do {
            try keychain.write(tokens.encoded())
            unsaved = nil
        } catch {
            if unsaved == nil {
                let cause = Self.writeCause(error)
                Logger.strava.error("""
                \(cause, privacy: .public): the tokens are kept in memory and written again on each access
                """)
            }
            unsaved = tokens
        }
    }

    /// Why writing the tokens failed: the Keychain's operation and `OSStatus`, or the encoding.
    private static func writeCause(_ error: any Error) -> String {
        (error as? KeychainError)?.cause ?? "Encoding the tokens: \(type(of: error))"
    }
}
