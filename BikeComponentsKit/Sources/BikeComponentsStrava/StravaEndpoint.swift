import Foundation

/// A Strava API request (ADR-0025). Its `template` names it in logs and error details, which
/// never hold the real path or the query (ADR-0011, ADR-0016).
enum StravaEndpoint: Sendable {
    case athlete
    case gear(id: String)
    /// One page, newest first, strictly before `before` (from the newest when `nil`).
    case activities(before: Date?, perPage: Int)

    var template: String {
        switch self {
        case .athlete: "GET /athlete"
        case .gear: "GET /gear/{id}"
        case .activities: "GET /athlete/activities"
        }
    }

    /// `nil` for an ID that isn't a gear ID (`isGearID(_:)`), which could otherwise send the
    /// token to another path than the template names.
    var url: URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.strava.com"
        switch self {
        case .athlete:
            components.path = "/api/v3/athlete"
        case let .gear(id):
            guard isGearID(id) else { return nil }
            components.path = "/api/v3/gear/\(id)"
        case let .activities(before, perPage):
            components.path = "/api/v3/athlete/activities"
            var query: [URLQueryItem] = []
            if let before {
                query.append(URLQueryItem(name: "before", value: String(Int(before.timeIntervalSince1970))))
            }
            query.append(URLQueryItem(name: "per_page", value: String(perPage)))
            components.queryItems = query
        }
        return components.url
    }
}

/// Whether `id` is ASCII letters and digits, as Strava's gear IDs are (`b12345678`).
func isGearID(_ id: String) -> Bool {
    !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
}
