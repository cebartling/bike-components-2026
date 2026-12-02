import Foundation
import os

/// Why the Strava adapter can't be configured (ADR-0013, ADR-0025). The launch fails with it,
/// and `README.md` maps the field to its build setting.
public enum StravaConfigurationError: Error, Sendable, Equatable, CustomStringConvertible {
    case brokerHostEmpty
    /// The host can't be a URL's host, such as `https://…`, `host:8443` or `host/path`.
    case brokerHostInvalid

    public var description: String {
        switch self {
        case .brokerHostEmpty: "StravaConfiguration.brokerHost is empty"
        case .brokerHostInvalid: "StravaConfiguration.brokerHost isn't a host name"
        }
    }
}

/// The Strava adapter's settings, read from `Info.plist` by the composition root (ADR-0013).
public struct StravaConfiguration: Sendable {
    /// The token broker's host, such as `broker.example.com` (ADR-0023).
    package let brokerHost: String

    /// A failure fails the launch, so it is logged here, once (ADR-0016), without the host.
    public init(brokerHost: String) throws(StravaConfigurationError) {
        let host = brokerHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else {
            Logger.strava.error("StravaConfiguration: brokerHostEmpty")
            throw .brokerHostEmpty
        }
        // The same URL the broker's requests build, so a host that passes here never fails there
        // (ADR-0013: a bad setting fails the launch, not each call).
        guard BrokerEndpoint.revoke(token: "").url(host: host) != nil else {
            Logger.strava.error("StravaConfiguration: brokerHostInvalid")
            throw .brokerHostInvalid
        }
        self.brokerHost = host
    }
}
