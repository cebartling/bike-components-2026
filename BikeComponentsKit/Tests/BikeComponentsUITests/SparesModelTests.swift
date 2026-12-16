import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

private let bikeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

/// `component` with no installation: never on a bike.
private func spare(_ component: Component) -> ComponentHistory {
    ComponentHistory(component: component, installations: [], serviceRecords: [])
}

private func shown(_ model: SparesModel) -> SparesModel.Shown? {
    guard case let .shown(shown) = model.content else {
        Issue.record("Expected the components, got \(model.content)")
        return nil
    }
    return shown
}

struct `Spares and retired screen` {
    /// The chain's month ran out ten days ago, counted from its first installation; the tyre
    /// was never installed or serviced, so it is fine; the pedals aren't tracked. A retired
    /// component has no status (ADR-0034).
    @Test func `spares show with their service status, retired components in their own section`() async {
        let monthly = ServiceInterval(distance: nil, rideTime: nil, months: 1)
        let chain = component(.chain, interval: monthly)
        let tyre = component(.tyre, interval: monthly)
        let pedals = component(.pedals)
        let rotor = component(.rotor, interval: monthly, retired: ago(day))
        let model = fakes(
            bikes: [Bike(id: bikeID, gearID: nil, name: "Road")],
            histories: [
                spare(pedals),
                history(rotor, on: bikeID, from: ago(10 * day), until: ago(day)),
                spare(tyre),
                history(chain, on: bikeID, from: ago(40 * day), until: ago(35 * day)),
            ],
        ).sparesModel(syncModel: Fakes().model())

        await model.load()

        #expect(shown(model) == SparesModel.Shown(
            spares: [
                SparesModel.Spare(component: chain, status: .overdue),
                SparesModel.Spare(component: tyre, status: .fine),
                SparesModel.Spare(component: pedals, status: nil),
            ],
            retired: [rotor],
        ))
    }

    /// The chain was on the linked bike for the ride, so its distance counts: the status needs the
    /// bikes and the cache.
    @Test func `a spare's status counts the cached rides from its earlier installations`() async {
        let chain = component(.chain, interval: ServiceInterval(
            distance: Measurement(value: 100, unit: .kilometers),
            rideTime: nil,
            months: nil,
        ))
        var fakes = fakes(
            bikes: [Bike(id: bikeID, gearID: "b1", name: nil)],
            histories: [history(chain, on: bikeID, from: ago(10 * day), until: ago(day))],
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
        let model = fakes.sparesModel(syncModel: fakes.model())

        await model.load()

        #expect(shown(model)?.spares == [SparesModel.Spare(component: chain, status: .overdue)])
    }

    @Test func `components on a bike aren't listed`() async {
        let model = fakes(
            bikes: [Bike(id: bikeID, gearID: nil, name: nil)],
            histories: [history(component(.chain), on: bikeID, from: ago(day))],
        ).sparesModel(syncModel: Fakes().model())

        await model.load()

        #expect(shown(model) == SparesModel.Shown(spares: [], retired: []))
    }

    /// The bike screen's order: the kinds' order, then by name, case-insensitive and numeric,
    /// unnamed last.
    @Test func `both sections list in the kinds' order, then by name`() async {
        let spares = [component(.tyre, name: "Front"), component(.chain), component(.chain, name: "b10"),
                      component(.chain, name: "B2")]
        let retired = [component(.tyre, name: "Front", retired: ago(day)), component(.chain, retired: ago(day)),
                       component(.chain, name: "B2", retired: ago(day))]
        let model = fakes(bikes: [], histories: (spares + retired).map(spare))
            .sparesModel(syncModel: Fakes().model())

        await model.load()

        #expect(shown(model)?.spares.map(\.component) == [spares[3], spares[2], spares[1], spares[0]])
        #expect(shown(model)?.retired == [retired[2], retired[1], retired[0]])
    }

    @Test func `components that can't be read fail the load`() async {
        let model = fakes(
            bikes: [],
            histories: [],
            failures: [.components: .unreadableRecord(detail: "ComponentRecord without a kind")],
        ).sparesModel(syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .failed(.unreadableRecord(detail: "ComponentRecord without a kind")))
    }

    @Test func `bikes that can't be read fail the load`() async {
        var fakes = fakes(bikes: [], histories: [])
        fakes.bikeRepository = FakeBikeRepository(bikes: [], failures: [.bikes: .storeFailed(detail: "Fetch: X 1")])
        let model = fakes.sparesModel(syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .failed(.storeFailed(detail: "Fetch: X 1")))
    }

    @Test func `a cache that can't be read fails the load`() async {
        var fakes = fakes(bikes: [], histories: [])
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.load: .storeFailed(detail: "Cache read: X 1")])
        let model = fakes.sparesModel(syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .failed(.storeFailed(detail: "Cache read: X 1")))
    }

    @Test func `the add sheet adds a spare`() {
        let model = fakes(bikes: [], histories: []).sparesModel(syncModel: Fakes().model())

        model.showAddSpare()

        #expect(model.sheet == .addSpare)
        #expect(model.makeAddModel().target == .spare)
    }

    @Test func `a spare added from the sheet is listed on the next load`() async {
        let model = fakes(bikes: [], histories: []).sparesModel(syncModel: Fakes().model())
        let addModel = model.makeAddModel()
        addModel.kind = .cassette

        #expect(await addModel.add(distanceUnit: .kilometers))
        await model.load()

        #expect(shown(model)?.spares.map(\.component.kind) == [.cassette])
    }
}
