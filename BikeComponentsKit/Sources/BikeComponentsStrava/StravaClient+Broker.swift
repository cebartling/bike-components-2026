import BikeComponentsCore
import Foundation
import os

/// The token broker's routes (ADR-0023, ADR-0025). Never retried: a repeated `POST` could act
/// twice (ADR-0011).
extension StravaClient {
    /// Exchanges an authorization code for tokens.
    @concurrent
    func exchange(code: String) async throws(SourceError) -> TokenResponse {
        let endpoint = BrokerEndpoint.token(code: code)
        let (data, attempt) = try await post(endpoint)
        return try decode(TokenResponse.self, from: data, call(endpoint), attempt)
    }

    /// Exchanges a refresh token for new tokens. Strava may rotate the refresh token.
    @concurrent
    func refresh(refreshToken: String) async throws(SourceError) -> TokenResponse {
        let endpoint = BrokerEndpoint.refresh(refreshToken: refreshToken)
        let (data, attempt) = try await post(endpoint)
        return try decode(TokenResponse.self, from: data, call(endpoint), attempt)
    }

    /// Revokes the authorization the token belongs to. The broker answers `204`.
    @concurrent
    func revoke(token: String) async throws(SourceError) {
        _ = try await post(.revoke(token: token))
    }

    private func call(_ endpoint: BrokerEndpoint) -> Call {
        Call(template: endpoint.template, service: .broker)
    }

    private func post(_ endpoint: BrokerEndpoint) async throws(SourceError) -> (Data, Int) {
        let call = call(endpoint)
        guard let url = endpoint.url(host: configuration.brokerHost),
              let body = try? JSONEncoder().encode(endpoint.body)
        else { throw invalidURL(call) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request, call)
    }

    /// A broker answer that isn't a success, by its `error` code, then its status (ADR-0025's
    /// table). Only Strava's refusals (`provider_rejected`) may reject tokens: the broker's own
    /// `4xx` would otherwise mark every device's tokens refused after a misdeploy.
    func brokerOutcome(of response: HTTPURLResponse, _ data: Data, _ call: Call, _ attempt: Int) -> Outcome {
        let status = response.statusCode
        // A body that isn't the broker's error shape has no code: the default row covers it.
        let code = (try? JSONDecoder().decode(BrokerErrorResponse.self, from: data))
            .map(\.error)
            .flatMap { BrokerErrorResponse.knownCodes.contains($0) ? $0 : nil }
        let cause = code.map { "HTTP \(status) \($0)" } ?? "HTTP \(status)"
        switch (code, status) {
        case ("provider_rejected"?, 429):
            // No usage headers reach the app, so this is the next quarter hour (ADR-0025).
            let resetsAt = rateLimitReset(of: response, now: now())
            return .failure(failure(.rateLimited(resetsAt: resetsAt), call, attempt, cause: cause))
        case ("provider_rejected"?, 400 ..< 500):
            return .failure(failure(.authorizationRejected, call, attempt, cause: cause))
        case ("rate_limited"?, 429):
            let resetsAt = retryAfter(response).map { now().addingTimeInterval($0) }
                ?? rateLimitReset(of: response, now: now())
            return .failure(failure(.rateLimited(resetsAt: resetsAt), call, attempt, cause: cause))
        default:
            return .failure(unavailable(call, attempt, cause: cause))
        }
    }

    /// `Retry-After` as whole seconds, at most a day. Anything else (an HTTP date, `nan`, a
    /// negative or huge value) is `nil`, so no reset date is ever non-finite or absurd.
    private func retryAfter(_ response: HTTPURLResponse) -> TimeInterval? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After").flatMap({ Int($0) }),
              (1 ... 86400).contains(value)
        else { return nil }
        return TimeInterval(value)
    }
}
