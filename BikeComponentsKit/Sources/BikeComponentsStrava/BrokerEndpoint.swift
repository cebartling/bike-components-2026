import Foundation

/// A request to the token broker's routes for this app (ADR-0023). Tokens and codes travel only
/// in the JSON body, never in the URL (ADR-0011).
enum BrokerEndpoint: Sendable {
    case token(code: String)
    case refresh(refreshToken: String)
    case revoke(token: String)

    /// ADR-0023: this app's key in the broker's routes.
    private static let app = "bike-components"

    var template: String {
        "POST /v1/\(Self.app)/\(route)"
    }

    var body: [String: String] {
        switch self {
        case let .token(code): ["code": code]
        case let .refresh(refreshToken): ["refresh_token": refreshToken]
        case let .revoke(token): ["token": token]
        }
    }

    /// `nil` only for a host that can't be a URL's host.
    func url(host: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/v1/\(Self.app)/\(route)"
        return components.url
    }

    private var route: String {
        switch self {
        case .token: "token"
        case .refresh: "refresh"
        case .revoke: "revoke"
        }
    }
}

/// The sign-in's routes, which the web authentication session opens and returns from (ADR-0023).
extension BrokerEndpoint {
    static let callbackPath = "/v1/\(app)/callback"

    /// `GET /v1/bike-components/authorize?state=…`. `nil` only for a host that can't be a URL's host.
    static func authorizeURL(host: String, state: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/v1/\(app)/authorize"
        components.queryItems = [URLQueryItem(name: "state", value: state)]
        return components.url
    }
}

/// The broker's answer to `/token` and `/refresh` (ADR-0023). `scope` comes only from `/token`,
/// when Strava returns it.
struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    /// Seconds since the epoch.
    let expiresAt: Int
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
        case scope
    }
}

/// The broker's error answer, `{"error": "<code>"}` (ADR-0023).
struct BrokerErrorResponse: Decodable {
    let error: String

    enum CodingKeys: String, CodingKey {
        case error
    }

    /// The codes the broker's ADR-0002 lists. Only these reach a detail or a log: an unknown
    /// value came from a body, which a detail never holds (ADR-0011).
    static let knownCodes: Set<String> = [
        "provider_rejected", "rate_limited", "provider_unavailable", "bad_request",
        "not_found", "method_not_allowed", "payload_too_large", "app_not_configured",
    ]
}
