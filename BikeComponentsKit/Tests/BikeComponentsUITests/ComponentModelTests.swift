import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

private let roadID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let gravelID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

private let road = Bike(id: roadID, gearID: "b1", name: "Road")
/// Unlinked and unnamed, so it has no name shown.
private let gravel = Bike(id: gravelID, gearID: nil, name: nil)

private func shown(_ model: ComponentModel) -> ComponentModel.Shown? {
    guard case let .shown(shown) = model.content else {
        Issue.record("Expected the component, got \(model.content)")
        return nil
    }
    return shown
}

/// The cache of a sync that completed an hour ago: Strava's bike `b1` and `rides`.
private func synced(_ rides: [StravaActivity]) -> StravaSnapshot {
    var snapshot = StravaSnapshot.empty
    snapshot.saveBikes([.fixture(gearID: "b1")], seenBy: ago(hour))
    snapshot.saveRides(rides, seenBy: ago(hour), resumeBefore: ago(day))
    snapshot.completeSync(startedAt: ago(hour))
    return snapshot
}

/// One installation for `history(_:_:records:)`: a bike, a start and an end.
private struct Window {
    let bike: UUID
    let start: Date
    let end: Date?

    static func on(_ bike: UUID, from start: Date, until end: Date? = nil) -> Window {
        Window(bike: bike, start: start, end: end)
    }
}

/// `component`'s history with an installation for each of `windows`.
private func history(
    _ component: Component,
    _ windows: [Window],
    records: [ServiceRecord] = [],
) -> ComponentHistory {
    ComponentHistory(
        component: component,
        installations: windows.map {
            Installation(id: UUID(), componentID: component.id, bikeID: $0.bike, start: $0.start, end: $0.end)
        },
        serviceRecords: records,
    )
}

/// ADR-0034: the component's screen, pushed from either list.
struct `Component screen` {
    /// 95 km since its installation is 95% of the chain's 100 km: due.
    @Test func `a component on a bike shows its fields, its bike, its wear and each measure`() async {
        let chain = Component(
            id: UUID(),
            kind: .chain,
            name: "Race",
            brand: "KMC",
            model: "X11",
            notes: "Waxed",
            purchased: ago(60 * day),
            retired: nil,
            interval: ServiceInterval(distance: Measurement(value: 100, unit: .kilometers), rideTime: nil, months: nil),
        )
        let history = history(chain, [.on(roadID, from: ago(30 * day))])
        let snapshot = synced([
            .fixture(gearID: "b1", start: ago(2 * day), distance: Measurement(value: 95, unit: .kilometers)),
        ])
        var fakes = fakes(bikes: [road], histories: [history])
        fakes.cache = FakeStravaCache(snapshot: snapshot, failures: [:])
        let model = fakes.componentModel(id: chain.id, syncModel: Fakes().model())

        await model.load()

        let wear = ComponentWear(history, bikes: [road], snapshot: snapshot, calendar: utcCalendar, now: now)
        #expect(shown(model) == ComponentModel.Shown(
            component: chain,
            place: .bike(.named("Road")),
            wear: wear,
            installations: [
                ComponentModel.InstallationOnBike(installation: history.installations[0], bike: .named("Road")),
            ],
            serviceRecords: [],
        ))
        #expect(shown(model)?.wear.status == .due)
    }

    @Test func `installations show newest first, each under its bike's name shown`() async {
        let chain = component(.chain)
        let history = history(chain, [
            .on(gravelID, from: ago(30 * day), until: ago(20 * day)),
            .on(roadID, from: ago(20 * day)),
        ])
        let model = fakes(bikes: [road, gravel], histories: [history])
            .componentModel(id: chain.id, syncModel: Fakes().model())

        await model.load()

        #expect(shown(model)?.installations == [
            ComponentModel.InstallationOnBike(installation: history.installations[1], bike: .named("Road")),
            ComponentModel.InstallationOnBike(installation: history.installations[0], bike: .unnamed(.unlinked)),
        ])
    }

    @Test func `service records show newest first`() async {
        let chain = component(.chain)
        let records = [
            ServiceRecord(id: UUID(), componentID: chain.id, date: ago(20 * day), notes: "Cleaned"),
            ServiceRecord(id: UUID(), componentID: chain.id, date: ago(5 * day), notes: nil),
        ]
        let model = fakes(bikes: [], histories: [history(chain, [], records: records)])
            .componentModel(id: chain.id, syncModel: Fakes().model())

        await model.load()

        #expect(shown(model)?.serviceRecords == [records[1], records[0]])
    }

    @Test func `a component on no bike is a spare`() async {
        let chain = component(.chain)
        let history = history(chain, [.on(roadID, from: ago(30 * day), until: ago(day))])
        let model = fakes(bikes: [road], histories: [history])
            .componentModel(id: chain.id, syncModel: Fakes().model())

        await model.load()

        #expect(shown(model)?.place == .spare)
    }

    @Test func `a retired component shows when it was retired`() async {
        let chain = component(.chain, retired: ago(day))
        let model = fakes(bikes: [], histories: [history(chain, [])])
            .componentModel(id: chain.id, syncModel: Fakes().model())

        await model.load()

        #expect(shown(model)?.place == .retired(ago(day)))
    }

    /// The bike's deletion took its installations, but the components were read before it.
    @Test func `an installation on a bike deleted since has no bike name`() async {
        let chain = component(.chain)
        let history = history(chain, [.on(gravelID, from: ago(30 * day), until: ago(20 * day))])
        var fakes = fakes(bikes: [road, gravel], histories: [history])
        fakes.bikeRepository = FakeBikeRepository(bikes: [road], failures: [:])
        let model = fakes.componentModel(id: chain.id, syncModel: Fakes().model())

        await model.load()

        #expect(shown(model)?.installations == [
            ComponentModel.InstallationOnBike(installation: history.installations[0], bike: nil),
        ])
    }

    @Test func `a component that no longer exists shows it's gone`() async {
        let model = fakes(bikes: [], histories: [history(component(.chain), [])])
            .componentModel(id: UUID(), syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .gone)
    }

    @Test func `bikes that can't be read fail the load`() async {
        var fakes = fakes(bikes: [], histories: [])
        fakes.bikeRepository = FakeBikeRepository(bikes: [], failures: [.bikes: .storeFailed(detail: "Fetch: X 1")])
        let model = fakes.componentModel(id: UUID(), syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .failed(.storeFailed(detail: "Fetch: X 1")))
    }

    @Test func `a cache that can't be read fails the load`() async {
        var fakes = fakes(bikes: [], histories: [])
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.load: .storeFailed(detail: "Cache read: X 1")])
        let model = fakes.componentModel(id: UUID(), syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .failed(.storeFailed(detail: "Cache read: X 1")))
    }

    @Test func `components that can't be read fail the load`() async {
        let model = fakes(
            bikes: [],
            histories: [],
            failures: [.components: .unreadableRecord(detail: "ComponentRecord without a kind")],
        ).componentModel(id: UUID(), syncModel: Fakes().model())

        await model.load()

        #expect(model.content == .failed(.unreadableRecord(detail: "ComponentRecord without a kind")))
    }
}
