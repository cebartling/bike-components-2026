import Foundation

/// The Strava tokens, kept together in one Keychain item as one JSON value, so a rotated refresh
/// token and its access token are always saved together (ADR-0025).
struct StoredTokens: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var scopes: [String]
    /// Strava refused these tokens: no request uses them until a new connection replaces them.
    var rejected: Bool

    enum CodingKeys: String, CodingKey {
        case accessToken, refreshToken, expiresAt, scopes, rejected
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(self)
    }
}

extension StoredTokens {
    init(decoding data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        self = try decoder.decode(Self.self, from: data)
    }
}
