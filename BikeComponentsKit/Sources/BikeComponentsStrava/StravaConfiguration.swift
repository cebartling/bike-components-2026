import Foundation

/// Why the Strava adapter can't be configured (ADR-0013, ADR-0025). The launch fails with it,
/// and `README.md` maps the field to its build setting.
public enum StravaConfigurationError: Error, Sendable, Equatable, CustomStringConvertible {
    case brokerHostEmpty

    public var description: String {
        switch self {
        case .brokerHostEmpty: "StravaConfiguration.brokerHost is empty"
        }
    }
}

/// The Strava adapter's settings, read from `Info.plist` by the composition root (ADR-0013).
public struct StravaConfiguration: Sendable {
    /// The token broker's host, such as `broker.example.com` (ADR-0023).
    package let brokerHost: String

    public init(brokerHost: String) throws(StravaConfigurationError) {
        let host = brokerHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { throw .brokerHostEmpty }
        self.brokerHost = host
    }
}
