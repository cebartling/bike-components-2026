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

    @Test func `a broker host is kept without surrounding whitespace`() throws {
        let configuration = try StravaConfiguration(brokerHost: " broker.invalid\n")

        #expect(configuration.brokerHost == "broker.invalid")
    }
}
