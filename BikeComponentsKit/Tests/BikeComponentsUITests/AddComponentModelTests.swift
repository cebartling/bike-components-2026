import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

private let bikeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

/// Both repositories over one app data holding the bike, as the store holds them.
private func fakes(failures: [FakeComponentRepository.Method: RepositoryError] = [:]) -> Fakes {
    let data = FakeAppData(
        bikes: [Bike(id: bikeID, gearID: nil, name: "Road")],
        components: [],
        installations: [],
        serviceRecords: [],
    )
    var fakes = Fakes()
    fakes.bikeRepository = FakeBikeRepository(data: data, failures: [:])
    fakes.componentRepository = FakeComponentRepository(data: data, failures: failures)
    return fakes
}

/// The interval's fields as typed: empty by default.
struct IntervalFields {
    var distance = ""
    var hours = ""
    var months = ""
}

/// Forwards to `fake`, running `during` inside `add` before the fake adds, so a test sees the
/// sheet while the port call runs.
private final class ProbingComponentRepository: ComponentRepository {
    let fake: FakeComponentRepository
    let during: @Sendable () async -> Void

    init(fake: FakeComponentRepository, during: @escaping @Sendable () async -> Void) {
        self.fake = fake
        self.during = during
    }

    func components() async throws(RepositoryError) -> [ComponentHistory] {
        try await fake.components()
    }

    func add(_ history: ComponentHistory) async throws(RepositoryError) -> ComponentAddOutcome {
        await during()
        return try await fake.add(history)
    }

    func change(
        _ id: UUID,
        _ change: ComponentChange,
        now: Date,
    ) async throws(RepositoryError) -> ComponentChangeOutcome {
        try await fake.change(id, change, now: now)
    }

    func deleteComponent(_ id: UUID) async throws(RepositoryError) {
        try await fake.deleteComponent(id)
    }
}

/// What the sheet showed while its add ran, and what a second tap on Add then answered. It
/// looks once, so a second add that reached the port wouldn't run it again.
private final class AddProbe {
    struct Seen: Equatable {
        let isAdding: Bool
        let canAdd: Bool
        let secondAdd: Bool
    }

    var model: AddComponentModel?
    private(set) var seen: Seen?
    private var looked = false

    func look() async {
        guard let model, !looked else { return }
        looked = true
        let isAdding = model.isAdding
        let canAdd = model.canAdd
        seen = await Seen(isAdding: isAdding, canAdd: canAdd, secondAdd: model.add(distanceUnit: .kilometers))
    }
}

private func storedHistories(_ fakes: Fakes) async throws -> [ComponentHistory] {
    try await fakes.componentRepository.components()
}

struct `Add component sheet` {
    @Test func `a component is added on the bike from the time chosen`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.kind = .tyre
        model.name = " Front "
        model.brand = "Brand"
        model.model = "Model"
        model.notes = "Notes"
        model.installed = ago(2 * hour)

        #expect(await model.add(distanceUnit: .kilometers))

        let histories = try await storedHistories(fakes)
        let history = try #require(histories.first)
        #expect(histories.count == 1)
        #expect(history.component == Component(
            id: history.component.id,
            kind: .tyre,
            name: "Front",
            brand: "Brand",
            model: "Model",
            notes: "Notes",
            purchased: nil,
            retired: nil,
            interval: nil,
        ))
        #expect(history.installations.map(\.bikeID) == [bikeID])
        #expect(history.installations.map(\.start) == [ago(2 * hour)])
        #expect(history.installations.map(\.end) == [nil])
        #expect(history.serviceRecords.isEmpty)
        #expect(history.bikeID == bikeID)
        #expect(model.failure == nil)
    }

    /// The installation time isn't used, not even checked: a spare is on no bike (ADR-0034), and
    /// an installation after now would be refused.
    @Test func `a spare is added with no installation`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.spare)
        model.kind = .cassette
        model.name = "Spare"
        model.installed = now.addingTimeInterval(hour)

        #expect(await model.add(distanceUnit: .kilometers))

        let histories = try await storedHistories(fakes)
        let history = try #require(histories.first)
        #expect(histories.count == 1)
        #expect(history.component.kind == .cassette)
        #expect(history.component.name == "Spare")
        #expect(history.installations.isEmpty)
        #expect(history.bikeID == nil)
        #expect(model.failure == nil)
    }

    @Test func `the installation time defaults to now, with a chain and no purchase date`() {
        let model = fakes().addComponentModel(.bike(bikeID))

        #expect(model.installed == now)
        #expect(model.kind == .chain)
        #expect(!model.hasPurchaseDate)
        #expect(model.canAdd)
    }

    @Test func `a purchase date is kept when chosen`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.hasPurchaseDate = true
        model.purchased = ago(30 * 24 * hour)

        #expect(await model.add(distanceUnit: .kilometers))

        #expect(try await storedHistories(fakes).map(\.component.purchased) == [ago(30 * 24 * hour)])
    }

    @Test func `a purchase date that isn't chosen isn't kept`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.purchased = ago(30 * 24 * hour)

        #expect(await model.add(distanceUnit: .kilometers))

        #expect(try await storedHistories(fakes).map(\.component.purchased) == [nil])
    }

    /// ADR-0034: 3,000 km stays 3,000 km, and 2,000 mi stays 2,000 mi.
    @Test(arguments: [UnitLength.kilometers, .miles])
    func `an interval keeps each measure as typed, the distance in the unit typed`(unit: UnitLength) async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.intervalDistance = "3000"
        model.intervalRideHours = "40"
        model.intervalMonths = "6"

        #expect(await model.add(distanceUnit: unit))

        let interval = try #require(try await storedHistories(fakes).first?.component.interval)
        #expect(interval.distance == Measurement(value: 3000, unit: unit))
        #expect(interval.distance?.unit == unit)
        #expect(interval.rideTime == .seconds(40 * 3600))
        #expect(interval.months == 6)
    }

    @Test func `one measure is enough, and the others stay empty`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.intervalMonths = "12"

        #expect(await model.add(distanceUnit: .kilometers))

        let interval = try await storedHistories(fakes).first?.component.interval
        #expect(interval == ServiceInterval(distance: nil, rideTime: nil, months: 12))
    }

    /// A pasted number can bring spaces with it.
    @Test func `spaces around a number are ignored`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.intervalRideHours = " 40 "

        #expect(await model.add(distanceUnit: .kilometers))

        let interval = try await storedHistories(fakes).first?.component.interval
        #expect(interval == ServiceInterval(distance: nil, rideTime: .seconds(40 * 3600), months: nil))
    }

    @Test func `empty interval fields add a component that isn't tracked`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.intervalDistance = " "

        #expect(await model.add(distanceUnit: .kilometers))

        #expect(try await storedHistories(fakes).map(\.component.interval) == [nil])
    }

    /// ADR-0035: a field holds a whole number or nothing. A typing keyboard or a paste can bring
    /// anything else, which is refused, not read as the number it starts with.
    @Test(arguments: [
        IntervalFields(distance: "0"),
        IntervalFields(hours: "-1"),
        IntervalFields(months: "0"),
        IntervalFields(distance: "3.5"),
        IntervalFields(distance: "3,000"),
        IntervalFields(months: "12abc"),
        IntervalFields(hours: "+5"),
        // More hours than a duration holds, and a number too large for an `Int`.
        IntervalFields(hours: String(Int.max)),
        IntervalFields(months: "99999999999999999999"),
    ])
    func `a measure that isn't a whole number above zero can't be added`(fields: IntervalFields) async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.intervalDistance = fields.distance
        model.intervalRideHours = fields.hours
        model.intervalMonths = fields.months

        #expect(!model.intervalIsValid)
        #expect(!model.canAdd)
        #expect(await !model.add(distanceUnit: .kilometers))
        #expect(try await storedHistories(fakes).isEmpty)
    }

    /// ADR-0034: a sheet whose bike is gone by the time it saves says so and adds nothing.
    @Test func `a bike that is gone says so and adds nothing`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        try await fakes.bikeRepository.delete(bikeID)

        #expect(await !model.add(distanceUnit: .kilometers))

        #expect(model.failure == .bikeGone)
        #expect(try await storedHistories(fakes).isEmpty)
    }

    @Test func `an installation after now is refused and adds nothing`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.installed = now.addingTimeInterval(hour)

        #expect(await !model.add(distanceUnit: .kilometers))

        #expect(model.failure == .refused(.afterNow))
        #expect(try await storedHistories(fakes).isEmpty)
    }

    /// A refused add writes nothing, so the corrected one adds the component, once, and clears
    /// the failure.
    @Test func `an add retried after a refusal adds the component once`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))
        model.installed = now.addingTimeInterval(hour)
        #expect(await !model.add(distanceUnit: .kilometers))
        model.installed = ago(hour)

        #expect(await model.add(distanceUnit: .kilometers))

        #expect(model.failure == nil)
        #expect(try await storedHistories(fakes).map(\.installations.count) == [1])
    }

    @Test func `while the add runs, the sheet shows it and takes no second add`() async throws {
        let fakes = fakes()
        let probe = AddProbe()
        let repository = ProbingComponentRepository(fake: fakes.componentRepository) { await probe.look() }
        let model = AddComponentModel(target: .bike(bikeID), componentRepository: repository, now: { now })
        probe.model = model

        #expect(await model.add(distanceUnit: .kilometers))

        #expect(probe.seen == AddProbe.Seen(isAdding: true, canAdd: false, secondAdd: false))
        #expect(!model.isAdding)
        #expect(model.canAdd)
        #expect(try await storedHistories(fakes).count == 1)
    }

    @Test func `a store failure shows and adds nothing`() async {
        let model = fakes(failures: [.add: .storeFailed(detail: "Save: X 1")]).addComponentModel(.bike(bikeID))

        #expect(await !model.add(distanceUnit: .kilometers))

        #expect(model.failure == .repository(.storeFailed(detail: "Save: X 1")))
    }

    /// The component keeps its `UUID` from the sheet's opening, so a repeated tap, or a retry
    /// after a save that failed late, adds it once (ADR-0034).
    @Test func `adding twice adds the component once`() async throws {
        let fakes = fakes()
        let model = fakes.addComponentModel(.bike(bikeID))

        #expect(await model.add(distanceUnit: .kilometers))
        #expect(await model.add(distanceUnit: .kilometers))

        #expect(try await storedHistories(fakes).count == 1)
    }

    @Test func `dismissing the failure clears it`() async {
        let model = fakes(failures: [.add: .storeFailed(detail: "Save: X 1")]).addComponentModel(.bike(bikeID))
        _ = await model.add(distanceUnit: .kilometers)

        model.dismissFailure()

        #expect(model.failure == nil)
    }
}
