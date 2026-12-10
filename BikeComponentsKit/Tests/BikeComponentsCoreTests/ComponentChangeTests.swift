import BikeComponentsCore
import Foundation
import Testing

private func chain(
    kind: ComponentKind = .chain,
    name: String? = nil,
    retired: Date? = nil,
    interval: ServiceInterval? = nil,
) -> Component {
    Component(
        id: .chainID,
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

struct `A component's bike` {
    @Test func `a component is on its open installation's bike`() {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(20), to: nil),
        ])

        #expect(history.bikeID == .bikeB)
    }

    @Test func `a spare is on no bike`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])

        #expect(history.bikeID == nil)
    }

    @Test func `a retired component is on no bike, even with an open installation stored`() {
        let history = ComponentHistory.chain(retired: .daysAgo(2), [.chain(1, from: .daysAgo(30), to: nil)])

        #expect(history.bikeID == nil)
    }

    /// Merged from two devices: the earlier open installation is read as ending when the next starts.
    @Test func `with two open installations stored, a component is on the later one's bike`() {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: nil),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])

        #expect(history.bikeID == .bikeB)
    }
}

struct `Editing a component` {
    @Test func `an edit replaces the component's fields`() throws {
        let interval = try #require(ServiceInterval(distance: nil, rideTime: nil, months: 12))
        var history = ComponentHistory(component: chain(), installations: [], serviceRecords: [])
        let edited = Component(
            id: .chainID,
            kind: .cassette,
            name: "Race cassette",
            brand: "Shimano",
            model: "CS-R8100",
            notes: "11-34",
            purchased: .daysAgo(40),
            retired: nil,
            interval: interval,
        )

        history.edit(edited)

        #expect(history.component == edited)
    }

    /// A retirement can't be undone (ADR-0034), and a copy edited before one mustn't undo it.
    @Test func `an edit keeps the component's retirement`() {
        var history = ComponentHistory(component: chain(retired: .daysAgo(2)), installations: [], serviceRecords: [])

        history.edit(chain(name: "Old chain", retired: nil))

        #expect(history.component == chain(name: "Old chain", retired: .daysAgo(2)))
    }

    @Test func `an edit can't retire a component`() {
        var history = ComponentHistory(component: chain(), installations: [], serviceRecords: [])

        history.edit(chain(retired: .daysAgo(2)))

        #expect(history.component.retired == nil)
    }

    @Test func `an edit keeps the component's UUID`() {
        var history = ComponentHistory(component: chain(), installations: [], serviceRecords: [])
        let other = Component(
            id: .numbered(99),
            kind: .tyre,
            name: nil,
            brand: nil,
            model: nil,
            notes: nil,
            purchased: nil,
            retired: nil,
            interval: nil,
        )

        history.edit(other)

        #expect(history.component == chain(kind: .tyre))
    }
}

/// `apply(_:now:)` runs the rule method each change names. The rules themselves are tested
/// with the methods.
struct `Applying a change` {
    private let onBikeA = ComponentHistory.chain(
        [.chain(1, from: .daysAgo(30), to: nil)],
        records: [.chain(2, on: .daysAgo(20), notes: "Waxed")],
    )

    @Test func `an edit replaces the component's fields`() throws {
        var history = onBikeA

        try history.apply(.edit(chain(name: "Race chain")), now: .historyNow)

        #expect(history.component == chain(name: "Race chain"))
    }

    @Test func `an install puts a spare on the bike`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])

        try history.apply(.install(onBike: .bikeB, start: .daysAgo(10)), now: .historyNow)

        #expect(history.bikeID == .bikeB)
        #expect(history.installations.last?.start == .daysAgo(10))
    }

    @Test func `a move puts the component on the other bike at the time given`() throws {
        var history = onBikeA

        try history.apply(.move(toBike: .bikeB, time: .daysAgo(10)), now: .historyNow)

        #expect(history.bikeID == .bikeB)
        #expect(history.installations.first == .chain(1, from: .daysAgo(30), to: .daysAgo(10)))
        #expect(history.installations.last?.start == .daysAgo(10))
    }

    @Test func `a removal makes the component a spare`() throws {
        var history = onBikeA

        try history.apply(.remove(time: .daysAgo(10)), now: .historyNow)

        #expect(history.installations == [.chain(1, from: .daysAgo(30), to: .daysAgo(10))])
    }

    @Test func `an installation edit changes its start and end`() throws {
        var history = onBikeA

        try history.apply(.editInstallation(.numbered(1), start: .daysAgo(40), end: .daysAgo(5)), now: .historyNow)

        #expect(history.installations == [.chain(1, from: .daysAgo(40), to: .daysAgo(5))])
    }

    @Test func `an installation delete removes it`() throws {
        var history = onBikeA

        try history.apply(.deleteInstallation(.numbered(1)), now: .historyNow)

        #expect(history.installations.isEmpty)
    }

    @Test func `a retirement retires the component at the time given`() throws {
        var history = onBikeA

        try history.apply(.retire(time: .daysAgo(10)), now: .historyNow)

        #expect(history.component.retired == .daysAgo(10))
        #expect(history.installations == [.chain(1, from: .daysAgo(30), to: .daysAgo(10))])
    }

    @Test func `a service is logged at the date given, with its notes`() throws {
        var history = onBikeA

        try history.apply(.addServiceRecord(date: .daysAgo(5), notes: "New chain pins"), now: .historyNow)

        #expect(history.serviceRecords.count == 2)
        #expect(history.serviceRecords.last?.date == .daysAgo(5))
        #expect(history.serviceRecords.last?.notes == "New chain pins")
    }

    @Test func `a service record edit changes its date and notes`() throws {
        var history = onBikeA

        try history.apply(.editServiceRecord(.numbered(2), date: .daysAgo(15), notes: nil), now: .historyNow)

        #expect(history.serviceRecords == [.chain(2, on: .daysAgo(15))])
    }

    @Test func `a service record delete removes it`() throws {
        var history = onBikeA

        try history.apply(.deleteServiceRecord(.numbered(2)), now: .historyNow)

        #expect(history.serviceRecords.isEmpty)
    }

    @Test func `a refused change throws the rule's error and changes nothing`() {
        expectRefused(.afterNow, onBikeA) {
            try $0.apply(.remove(time: .justAfterNow), now: .historyNow)
        }
    }
}

struct `A change's target bike` {
    @Test func `an install or a move puts the component on a bike`() {
        #expect(ComponentChange.install(onBike: .bikeA, start: .daysAgo(1)).targetBikeID == .bikeA)
        #expect(ComponentChange.move(toBike: .bikeB, time: .daysAgo(1)).targetBikeID == .bikeB)
    }

    @Test(arguments: [
        ComponentChange.edit(chain()),
        .remove(time: .daysAgo(1)),
        .editInstallation(.numbered(1), start: .daysAgo(2), end: nil),
        .deleteInstallation(.numbered(1)),
        .retire(time: .daysAgo(1)),
        .addServiceRecord(date: .daysAgo(1), notes: nil),
        .editServiceRecord(.numbered(2), date: .daysAgo(1), notes: nil),
        .deleteServiceRecord(.numbered(2)),
    ])
    func `other changes put it on no bike`(change: ComponentChange) {
        #expect(change.targetBikeID == nil)
    }
}
