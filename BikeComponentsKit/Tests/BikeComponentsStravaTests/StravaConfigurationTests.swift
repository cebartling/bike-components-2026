import BikeComponentsStrava
import Testing

struct `Strava configuration` {
    @Test(arguments: ["", "   ", "\n"])
    func `an empty broker host is refused, naming the field`(host: String) {
        #expect(throws: StravaConfigurationError.brokerHostEmpty) {
            try StravaConfiguration(brokerHost: host)
        }
        let description = String(describing: StravaConfigurationError.brokerHostEmpty)
        #expect(description == "StravaConfiguration.brokerHost is empty")
    }

    /// `https:` is what an xcconfig makes of `https://host`, since `//` starts a comment (ADR-0013).
    @Test(arguments: ["https://broker.invalid", "https:", "broker.invalid:8443", "broker.invalid/v1", "broker invalid"])
    func `a broker host that can't be a URL's host is refused, so the launch fails`(host: String) {
        #expect(throws: StravaConfigurationError.brokerHostInvalid) {
            try StravaConfiguration(brokerHost: host)
        }
        let description = String(describing: StravaConfigurationError.brokerHostInvalid)
        #expect(description == "StravaConfiguration.brokerHost isn't a host name")
    }

    @Test func `a broker host is kept without surrounding whitespace`() throws {
        let configuration = try StravaConfiguration(brokerHost: " broker.invalid\n")

        #expect(configuration.brokerHost == "broker.invalid")
    }
}
