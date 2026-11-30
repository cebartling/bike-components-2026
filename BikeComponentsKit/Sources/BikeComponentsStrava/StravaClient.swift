import BikeComponentsCore
import Foundation
import os

/// Sends the adapter's requests (ADR-0011), to Strava's API and to the token broker, through
/// one transport: retries a transient failure of a `GET`, maps statuses and framework errors to
/// `SourceError`, and decodes. The broker's routes are in `StravaClient+Broker.swift`.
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

    /// Where a request goes, which decides how its answers are read.
    enum Service {
        /// Strava's API: `GET`s, retried, mapped by status.
        case api
        /// The token broker: `POST`s, never retried, mapped by their `error` code (ADR-0025).
        case broker
    }

    /// One request: its endpoint template, which names it in logs and details, and its service.
    struct Call {
        let template: String
        let service: Service
    }

    /// What one attempt came to.
    enum Outcome {
        case success(Data)
        /// `cause` is public: a status or a `URLError` code (ADR-0016).
        case retry(cause: String)
        case failure(SourceError)
    }

    let transport: any HTTPTransport
    let configuration: StravaConfiguration
    let now: @Sendable () -> Date
    let sleep: @Sendable (Duration) async throws -> Void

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
        let call = Call(template: endpoint.template, service: .api)
        guard let url = endpoint.url else { throw invalidURL(call) }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, attempt) = try await send(request, call)
        return try decode(type, from: data, call, attempt)
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data, _ call: Call, _ attempt: Int) throws(SourceError) -> T {
        do {
            return try decodeResponse(type, from: data)
        } catch let .unreadableResponse(cause) {
            throw failure(.unreadableResponse(detail: "\(call.template): \(cause)"), call, attempt, cause: cause)
        } catch {
            throw failure(error, call, attempt, cause: "")
        }
    }

    func invalidURL(_ call: Call) -> SourceError {
        Logger.strava.fault("\(call.template, privacy: .public): invalid URL")
        return .unavailable(detail: "\(call.template): invalid URL")
    }

    /// Sends `request` until it succeeds or fails for good, returning the body and the attempt
    /// that got it. Checks for cancellation before each attempt (ADR-0011).
    func send(_ request: URLRequest, _ call: Call) async throws(SourceError) -> (Data, Int) {
        var attempt = 1
        while true {
            if Task.isCancelled {
                throw failure(.cancelled, call, attempt, cause: "before sending")
            }
            switch await send(request, call, attempt: attempt) {
            case let .success(data):
                return (data, attempt)
            case let .failure(error):
                throw error
            case let .retry(cause):
                let wait = Self.retryWaits[attempt - 1]
                Logger.strava.notice("""
                \(call.template, privacy: .public) attempt \(attempt, privacy: .public) failed with \
                \(cause, privacy: .public); retrying in \(String(describing: wait), privacy: .public)
                """)
                do {
                    try await sleep(wait)
                } catch {
                    throw failure(.cancelled, call, attempt, cause: "during the retry wait")
                }
                attempt += 1
            }
        }
    }

    private func send(_ request: URLRequest, _ call: Call, attempt: Int) async -> Outcome {
        let started = ContinuousClock.now
        do {
            let (data, response) = try await transport.send(request)
            Logger.strava.info("""
            \(call.template, privacy: .public) attempt \(attempt, privacy: .public): \
            HTTP \(response.statusCode, privacy: .public) in \
            \(String(describing: ContinuousClock.now - started), privacy: .public)
            """)
            if (200 ..< 300).contains(response.statusCode) {
                return .success(data)
            }
            switch call.service {
            case .api: return apiOutcome(of: response, call, attempt)
            case .broker: return brokerOutcome(of: response, data, call, attempt)
            }
        } catch {
            // ADR-0016's one line per request, for an attempt that got no answer.
            Logger.strava.info("""
            \(call.template, privacy: .public) attempt \(attempt, privacy: .public): \
            \(Self.cause(of: error), privacy: .public) in \
            \(String(describing: ContinuousClock.now - started), privacy: .public)
            """)
            return outcome(of: error, call, attempt)
        }
    }

    /// A thrown error for details and logs: a `URLError`'s code by name and number, or the
    /// error's type, never `String(describing:)` of the error, which can print the URL (ADR-0011).
    private static func cause(of error: any Error) -> String {
        guard let urlError = error as? URLError else { return "\(Swift.type(of: error))" }
        return "URLError \(codeNames[urlError.code] ?? "code") (\(urlError.code.rawValue))"
    }

    /// An API answer that isn't a success (ADR-0011's table).
    private func apiOutcome(of response: HTTPURLResponse, _ call: Call, _ attempt: Int) -> Outcome {
        let status = response.statusCode
        if status == 401 {
            return .failure(.authorizationRejected)
        }
        let cause = "HTTP \(status)"
        if status == 429 {
            let resetsAt = rateLimitReset(of: response, now: now())
            return .failure(failure(.rateLimited(resetsAt: resetsAt), call, attempt, cause: cause))
        }
        if Self.retriedStatuses.contains(status), attempt <= Self.retryWaits.count {
            // A thrown error checks cancellation first; an answer that arrived anyway does here,
            // so a cancelled task neither waits nor logs a retry.
            if Task.isCancelled {
                return .failure(failure(.cancelled, call, attempt, cause: "before the retry wait"))
            }
            return .retry(cause: cause)
        }
        return .failure(unavailable(call, attempt, cause: cause))
    }

    /// ADR-0011's order: cancellation first, whatever was thrown, then offline, then the rest.
    /// Only a `GET` is retried: a repeated `POST` could act twice.
    private func outcome(of error: any Error, _ call: Call, _ attempt: Int) -> Outcome {
        if Task.isCancelled {
            return .failure(failure(.cancelled, call, attempt, cause: "in flight"))
        }
        let cause = Self.cause(of: error)
        guard let urlError = error as? URLError else {
            return .failure(unavailable(call, attempt, cause: cause))
        }
        if Self.offlineCodes.contains(urlError.code) {
            return .failure(failure(.offline, call, attempt, cause: cause))
        }
        // A cancelled request in a task that isn't cancelled (an invalidated session) would
        // fail again, so it isn't retried.
        if call.service == .api, urlError.code != .cancelled, attempt <= Self.retryWaits.count {
            return .retry(cause: cause)
        }
        return .failure(unavailable(call, attempt, cause: cause))
    }

    func unavailable(_ call: Call, _ attempt: Int, cause: String) -> SourceError {
        failure(.unavailable(detail: "\(call.template): \(cause)"), call, attempt, cause: cause)
    }

    /// Logs the failure once, where it is mapped to a Core case, and returns it (ADR-0016).
    /// `cause` is the detail's parts after the template, all of them public.
    func failure(_ error: SourceError, _ call: Call, _ attempt: Int, cause: String) -> SourceError {
        let line = "\(call.template) attempt \(attempt): \(Self.name(of: error)) \(cause)"
        switch error {
        case .cancelled:
            Logger.strava.info("\(line, privacy: .public)")
        case let .rateLimited(resetsAt):
            Logger.strava.notice("\(line, privacy: .public), resets at \(resetsAt, privacy: .public)")
        case .offline, .notConnected:
            Logger.strava.notice("\(line, privacy: .public)")
        case .authorizationRejected, .unavailable, .unreadableResponse, .invalidCallback, .missingScopes:
            Logger.strava.error("\(line, privacy: .public)")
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
