import BikeComponentsCore
import Foundation
import os

/// Sends the adapter's Strava API requests (ADR-0011): builds each one with the bearer token,
/// retries a transient failure, maps statuses and framework errors to `SourceError`, and decodes.
struct StravaClient: Sendable {
    /// ADR-0011: at most two retries of a `GET`, after 1 and then 2 seconds.
    private static let retryWaits: [Duration] = [.seconds(1), .seconds(2)]
    private static let retriedStatuses: Set<Int> = [500, 502, 503, 504]
    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
    ]
    /// `URLError` codes by name, for details and logs (ADR-0011); others read as `code`.
    private static let codeNames: [URLError.Code: String] = [
        .timedOut: "timedOut",
        .cannotFindHost: "cannotFindHost",
        .cannotConnectToHost: "cannotConnectToHost",
        .networkConnectionLost: "networkConnectionLost",
        .dnsLookupFailed: "dnsLookupFailed",
        .badServerResponse: "badServerResponse",
        .cannotParseResponse: "cannotParseResponse",
        .secureConnectionFailed: "secureConnectionFailed",
        .cancelled: "cancelled",
        .notConnectedToInternet: "notConnectedToInternet",
        .dataNotAllowed: "dataNotAllowed",
        .internationalRoamingOff: "internationalRoamingOff",
    ]

    /// What one attempt came to.
    private enum Outcome {
        case success(Data)
        /// `cause` is public: a status or a `URLError` code (ADR-0016).
        case retry(cause: String)
        case failure(SourceError)
    }

    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void

    init(
        transport: any HTTPTransport,
        now: @escaping @Sendable () -> Date,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
    ) {
        self.transport = transport
        self.now = now
        self.sleep = sleep
    }

    /// Sends an authenticated `GET` and decodes its answer, off the caller's actor.
    ///
    /// A `401` is `authorizationRejected` and isn't logged as a failure here: the token store
    /// refreshes and retries it once, and logs the outcome (ADR-0025).
    @concurrent
    func get<T: Decodable>(
        _ type: T.Type,
        from endpoint: StravaEndpoint,
        token: String,
    ) async throws(SourceError) -> T {
        guard let url = endpoint.url else {
            Logger.strava.fault("\(endpoint.template, privacy: .public): invalid URL")
            throw .unavailable(detail: "\(endpoint.template): invalid URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, attempt) = try await send(request, endpoint)
        do {
            return try decodeResponse(type, from: data)
        } catch let .unreadableResponse(cause) {
            let error = SourceError.unreadableResponse(detail: "\(endpoint.template): \(cause)")
            throw failure(error, endpoint, attempt, cause: cause)
        } catch {
            throw failure(error, endpoint, attempt, cause: "")
        }
    }

    /// Sends `request` until it succeeds or fails for good, returning the body and the attempt
    /// that got it. Checks for cancellation before each attempt (ADR-0011).
    private func send(_ request: URLRequest, _ endpoint: StravaEndpoint) async throws(SourceError) -> (Data, Int) {
        var attempt = 1
        while true {
            if Task.isCancelled {
                throw failure(.cancelled, endpoint, attempt, cause: "before sending")
            }
            switch await send(request, endpoint, attempt: attempt) {
            case let .success(data):
                return (data, attempt)
            case let .failure(error):
                throw error
            case let .retry(cause):
                let wait = Self.retryWaits[attempt - 1]
                Logger.strava.notice("""
                \(endpoint.template, privacy: .public) attempt \(attempt, privacy: .public) failed with \
                \(cause, privacy: .public); retrying in \(String(describing: wait), privacy: .public)
                """)
                do {
                    try await sleep(wait)
                } catch {
                    throw failure(.cancelled, endpoint, attempt, cause: "during the retry wait")
                }
                attempt += 1
            }
        }
    }

    private func send(_ request: URLRequest, _ endpoint: StravaEndpoint, attempt: Int) async -> Outcome {
        let started = ContinuousClock.now
        do {
            let (data, response) = try await transport.send(request)
            Logger.strava.info("""
            \(endpoint.template, privacy: .public) attempt \(attempt, privacy: .public): \
            HTTP \(response.statusCode, privacy: .public) in \
            \(String(describing: ContinuousClock.now - started), privacy: .public)
            """)
            return outcome(of: response, data, endpoint, attempt)
        } catch {
            // ADR-0016's one line per request, for an attempt that got no answer.
            Logger.strava.info("""
            \(endpoint.template, privacy: .public) attempt \(attempt, privacy: .public): \
            \(Self.cause(of: error), privacy: .public) in \
            \(String(describing: ContinuousClock.now - started), privacy: .public)
            """)
            return outcome(of: error, endpoint, attempt)
        }
    }

    /// A thrown error for details and logs: a `URLError`'s code by name and number, or the
    /// error's type, never `String(describing:)` of the error, which can print the URL (ADR-0011).
    private static func cause(of error: any Error) -> String {
        guard let urlError = error as? URLError else { return "\(Swift.type(of: error))" }
        return "URLError \(codeNames[urlError.code] ?? "code") (\(urlError.code.rawValue))"
    }

    private func outcome(
        of response: HTTPURLResponse,
        _ data: Data,
        _ endpoint: StravaEndpoint,
        _ attempt: Int,
    ) -> Outcome {
        let status = response.statusCode
        if (200 ..< 300).contains(status) {
            return .success(data)
        }
        if status == 401 {
            return .failure(.authorizationRejected)
        }
        let cause = "HTTP \(status)"
        if status == 429 {
            let resetsAt = rateLimitReset(of: response, now: now())
            return .failure(failure(.rateLimited(resetsAt: resetsAt), endpoint, attempt, cause: cause))
        }
        if Self.retriedStatuses.contains(status), attempt <= Self.retryWaits.count {
            // A thrown error checks cancellation first; an answer that arrived anyway does here,
            // so a cancelled task neither waits nor logs a retry.
            if Task.isCancelled {
                return .failure(failure(.cancelled, endpoint, attempt, cause: "before the retry wait"))
            }
            return .retry(cause: cause)
        }
        return .failure(unavailable(endpoint, attempt, cause: cause))
    }

    /// ADR-0011's order: cancellation first, whatever was thrown, then offline, then the rest.
    private func outcome(of error: any Error, _ endpoint: StravaEndpoint, _ attempt: Int) -> Outcome {
        if Task.isCancelled {
            return .failure(failure(.cancelled, endpoint, attempt, cause: "in flight"))
        }
        let cause = Self.cause(of: error)
        guard let urlError = error as? URLError else {
            return .failure(unavailable(endpoint, attempt, cause: cause))
        }
        if Self.offlineCodes.contains(urlError.code) {
            return .failure(failure(.offline, endpoint, attempt, cause: cause))
        }
        // A cancelled request in a task that isn't cancelled (an invalidated session) would
        // fail again, so it isn't retried.
        if urlError.code != .cancelled, attempt <= Self.retryWaits.count {
            return .retry(cause: cause)
        }
        return .failure(unavailable(endpoint, attempt, cause: cause))
    }

    private func unavailable(_ endpoint: StravaEndpoint, _ attempt: Int, cause: String) -> SourceError {
        failure(.unavailable(detail: "\(endpoint.template): \(cause)"), endpoint, attempt, cause: cause)
    }

    /// Logs the failure once, where it is mapped to a Core case, and returns it (ADR-0016).
    /// `cause` is the detail's parts after the template, all of them public.
    private func failure(
        _ error: SourceError,
        _ endpoint: StravaEndpoint,
        _ attempt: Int,
        cause: String,
    ) -> SourceError {
        let template = endpoint.template
        switch error {
        case .cancelled:
            Logger.strava.info("""
            \(template, privacy: .public) attempt \(attempt, privacy: .public): cancelled \(cause, privacy: .public)
            """)
        case let .rateLimited(resetsAt):
            Logger.strava.notice("""
            \(template, privacy: .public) attempt \(attempt, privacy: .public): rateLimited until \
            \(resetsAt, privacy: .public)
            """)
        case .offline, .notConnected:
            Logger.strava.notice("""
            \(template, privacy: .public) attempt \(attempt, privacy: .public): \
            \(Self.name(of: error), privacy: .public) \(cause, privacy: .public)
            """)
        case .authorizationRejected, .unavailable, .unreadableResponse, .invalidCallback, .missingScopes:
            Logger.strava.error("""
            \(template, privacy: .public) attempt \(attempt, privacy: .public): \
            \(Self.name(of: error), privacy: .public) \(cause, privacy: .public)
            """)
        }
        return error
    }

    private static func name(of error: SourceError) -> String {
        switch error {
        case .notConnected: "notConnected"
        case .authorizationRejected: "authorizationRejected"
        case .rateLimited: "rateLimited"
        case .offline: "offline"
        case .unavailable: "unavailable"
        case .unreadableResponse: "unreadableResponse"
        case .cancelled: "cancelled"
        case .invalidCallback: "invalidCallback"
        case .missingScopes: "missingScopes"
        }
    }
}
