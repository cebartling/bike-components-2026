import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation

let day: TimeInterval = 24 * hour

/// Both repositories over one app data holding `bikes` and `histories`, as the store holds them.
func fakes(
    bikes: [Bike],
    histories: [ComponentHistory],
    failures: [FakeComponentRepository.Method: RepositoryError] = [:],
) -> Fakes {
    let data = FakeAppData(
        bikes: bikes,
        components: histories.map(\.component),
        installations: histories.flatMap(\.installations),
        serviceRecords: histories.flatMap(\.serviceRecords),
    )
    var fakes = Fakes()
    fakes.bikeRepository = FakeBikeRepository(data: data, failures: [:])
    fakes.componentRepository = FakeComponentRepository(data: data, failures: failures)
    return fakes
}

func component(
    _ kind: ComponentKind,
    name: String? = nil,
    interval: ServiceInterval? = nil,
    retired: Date? = nil,
) -> Component {
    Component(
        id: UUID(),
        kind: kind,
        name: name,
        brand: nil,
        model: nil,
        notes: nil,
        purchased: nil,
        retired: retired,
        interval: interval,
    )
}

/// `component` with one installation on `bike` from `start` until `end`.
func history(
    _ component: Component,
    on bike: UUID,
    from start: Date,
    until end: Date? = nil,
) -> ComponentHistory {
    ComponentHistory(
        component: component,
        installations: [Installation(id: UUID(), componentID: component.id, bikeID: bike, start: start, end: end)],
        serviceRecords: [],
    )
}
