import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

private let bikeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let otherBikeID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
private let day: TimeInterval = 24 * hour

/// Both repositories over one app data holding `bikes` and `histories`, as the store holds them.
private func fakes(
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

private func component(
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
private func history(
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

private func shownComponents(_ model: BikeModel) -> [BikeModel.ComponentOnBike]? {
    guard case let .shown(shown) = model.content else {
        Issue.record("Expected the bike, got \(model.content)")
        return nil
    }
    return shown.components
}

struct `Bike screen components` {
    /// The chain's distance needs wear, and an unlinked bike's rides can't be found. The tyre's
    /// months need none: 29 of the 31 days to its due date have passed.
    @Test func `the components on the bike show with their service status`() async {
        let chain = component(.chain, interval: ServiceInterval(
            distance: Measurement(value: 3000, unit: .kilometers),
            rideTime: nil,
            months: nil,
        ))
        let tyre = component(.tyre, interval: ServiceInterval(distance: nil, rideTime: nil, months: 1))
        let pedals = component(.pedals)
        let model = fakes(
            bikes: [Bike(id: bikeID, gearID: nil, name: "Road")],
            histories: [
                history(pedals, on: bikeID, from: ago(10 * day)),
                history(tyre, on: bikeID, from: ago(29 * day)),
                history(chain, on: bikeID, from: ago(10 * day)),
            ],
        ).bikeModel(id: bikeID, syncModel: Fakes().model())

        await model.load()

        #expect(shownComponents(model) == [
            BikeModel.ComponentOnBike(component: chain, status: .unknown(.unlinked)),
            BikeModel.ComponentOnBike(component: tyre, status: .due),
            BikeModel.ComponentOnBike(component: pedals, status: nil),
        ])
    }

    @Test func `a status counts the cached rides on the bike`() async {
        let chain = component(.chain, interval: ServiceInterval(
            distance: Measurement(value: 100, unit: .kilometers),
            rideTime: nil,
            months: nil,
        ))
        var fakes = fakes(
            bikes: [Bike(id: bikeID, gearID: "b1", name: nil)],
            histories: [history(chain, on: bikeID, from: ago(10 * day))],
        )
        var snapshot = StravaSnapshot.empty
        snapshot.saveBikes([.fixture(gearID: "b1")], seenBy: ago(hour))
        let ride = StravaActivity.fixture(
            gearID: "b1",
            start: ago(2 * day),
            distance: Measurement(value: 120, unit: .kilometers),
        )
        snapshot.saveRides([ride], seenBy: ago(hour), resumeBefore: ago(2 * day))
        snapshot.completeSync(startedAt: ago(hour))
        fakes.cache = FakeStravaCache(snapshot: snapshot, failures: [:])
        let model = fakes.bikeModel(id: bikeID, syncModel: fakes.model())

        await model.load()

        #expect(shownComponents(model) == [BikeModel.ComponentOnBike(component: chain, status: .overdue)])
    }

    @Test func `spares, retired components and those on another bike aren't shown`() async {
        let onBike = component(.chain)
        let model = fakes(
            bikes: [Bike(id: bikeID, gearID: nil, name: nil), Bike(id: otherBikeID, gearID: nil, name: nil)],
            histories: [
                history(onBike, on: bikeID, from: ago(10 * day)),
                history(component(.cassette), on: otherBikeID, from: ago(10 * day)),
                history(component(.tyre), on: bikeID, from: ago(10 * day), until: ago(day)),
                history(component(.rotor, retired: ago(day)), on: bikeID, from: ago(10 * day), until: ago(day)),
            ],
        ).bikeModel(id: bikeID, syncModel: Fakes().model())

        await model.load()

        #expect(shownComponents(model) == [BikeModel.ComponentOnBike(component: onBike, status: nil)])
    }

    /// The list's order: the kinds' order, then by name, case-insensitive and numeric, unnamed
    /// last, as the sidebar orders bikes.
    @Test func `components show in the kinds' order, then by name`() async {
        let tyre = component(.tyre, name: "Front")
        let unnamed = component(.chain)
        let chain10 = component(.chain, name: "b10")
        let chain2 = component(.chain, name: "B2")
        let model = fakes(
            bikes: [Bike(id: bikeID, gearID: nil, name: nil)],
            histories: [tyre, unnamed, chain10, chain2].map { history($0, on: bikeID, from: ago(day)) },
        ).bikeModel(id: bikeID, syncModel: Fakes().model())

        await model.load()

        #expect(shownComponents(model)?.map(\.component) == [chain2, chain10, unnamed, tyre])
    }

    @Test func `components that can't be read fail the load`() async {
        let model = fakes(
            bikes: [Bike(id: bikeID, gearID: nil, name: nil)],
            histories: [],
            failures: [.components: .unreadableRecord(detail: "ComponentRecord without a kind")],
        ).bikeModel(id: bikeID, syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .failed(.unreadableRecord(detail: "ComponentRecord without a kind")))
    }

    @Test func `the add sheet adds a component on this bike`() {
        let model = fakes(bikes: [Bike(id: bikeID, gearID: nil, name: nil)], histories: [])
            .bikeModel(id: bikeID, syncModel: Fakes().model())

        model.showAddComponent()

        #expect(model.sheet == .addComponent)
        #expect(model.makeAddModel().bikeID == bikeID)
    }
}
