import BikeComponentsCore
import Foundation
import Testing

struct `Installing a component` {
    @Test func `a spare can't be installed before a zero length installation from a merge`() throws {
        var history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(10), to: .daysAgo(5)),
            .chain(2, from: .daysAgo(10), to: .daysAgo(5)),
        ])
        history.deleteInstallation(.numbered(2))

        expectRefused(.overlaps, history) {
            try $0.install(on: .bikeB, at: .daysAgo(20), now: .historyNow)
        }
        try history.install(on: .bikeB, at: .daysAgo(5), now: .historyNow)

        #expect(history.installations.last?.end == nil)
        #expect(ComponentHistory.chain(history.installations) == history)
    }

    /// The new installation's `UUID` is random, so a tie in start would otherwise be ordered by chance.
    @Test(arguments: [
        UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!,
    ])
    func `a spare can't be installed at the start of a zero length installation from a merge`(stored: UUID) {
        let zeroLength = Installation(
            id: stored,
            componentID: .chainID,
            bikeID: .bikeA,
            start: .daysAgo(10),
            end: .daysAgo(10),
        )

        expectRefused(.overlaps, .chain([zeroLength])) {
            try $0.install(on: .bikeB, at: .daysAgo(10), now: .historyNow)
        }
    }

    @Test func `a spare is installed on a bike, open from the time given`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])

        try history.install(on: .bikeB, at: .daysAgo(10), now: .historyNow)

        let installed = try #require(history.installations.last)
        #expect(history.installations == [
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            Installation(id: installed.id, componentID: .chainID, bikeID: .bikeB, start: .daysAgo(10), end: nil),
        ])
    }

    @Test func `a component never installed can be installed now`() throws {
        var history = ComponentHistory.chain()

        try history.install(on: .bikeA, at: .historyNow, now: .historyNow)

        let installed = try #require(history.installations.first)
        #expect(history.installations == [
            Installation(id: installed.id, componentID: .chainID, bikeID: .bikeA, start: .historyNow, end: nil),
        ])
    }

    @Test func `a spare can be installed when its last installation ended`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])

        try history.install(on: .bikeB, at: .daysAgo(20), now: .historyNow)

        #expect(history.installations.map(\.start) == [.daysAgo(30), .daysAgo(20)])
    }

    @Test func `a component on a bike is moved, not installed`() {
        expectRefused(.alreadyInstalled, .chain([.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.install(on: .bikeB, at: .daysAgo(10), now: .historyNow)
        }
    }

    @Test func `a retired component can't be installed`() {
        expectRefused(.retired, .chain(retired: .daysAgo(5), [.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.install(on: .bikeB, at: .daysAgo(1), now: .historyNow)
        }
    }

    @Test func `an installation can't start after now`() {
        expectRefused(.afterNow, .chain()) {
            try $0.install(on: .bikeA, at: .justAfterNow, now: .historyNow)
        }
    }

    @Test func `an installation can't start before the last one ended`() {
        expectRefused(.overlaps, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.install(on: .bikeB, at: .daysAgo(25), now: .historyNow)
        }
    }

    @Test func `a spare can't be installed before its earlier installations, so only the latest is open`() {
        expectRefused(.overlaps, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.install(on: .bikeB, at: .daysAgo(40), now: .historyNow)
        }
    }
}

struct `Moving a component` {
    @Test func `a move ends the open installation and opens one on the other bike at the same time`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: nil)])

        try history.move(to: .bikeB, at: .daysAgo(10), now: .historyNow)

        let moved = try #require(history.installations.last)
        #expect(history.installations == [
            .chain(1, from: .daysAgo(30), to: .daysAgo(10)),
            Installation(id: moved.id, componentID: .chainID, bikeID: .bikeB, start: .daysAgo(10), end: nil),
        ])
    }

    @Test func `a spare can't be moved`() {
        expectRefused(.notInstalled, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.move(to: .bikeB, at: .daysAgo(10), now: .historyNow)
        }
    }

    @Test func `a retired component can't be moved`() {
        expectRefused(.retired, .chain(retired: .daysAgo(5), [.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.move(to: .bikeB, at: .daysAgo(1), now: .historyNow)
        }
    }

    @Test func `a move can't be after now`() {
        expectRefused(.afterNow, .chain([.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.move(to: .bikeB, at: .justAfterNow, now: .historyNow)
        }
    }

    @Test func `a move comes after the open installation started`() {
        expectRefused(.endNotAfterStart, .chain([.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.move(to: .bikeB, at: .daysAgo(30), now: .historyNow)
        }
    }
}

struct `Removing a component to the spares` {
    @Test func `removing ends the open installation at the time given`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: nil)])

        try history.remove(at: .daysAgo(10), now: .historyNow)

        #expect(history.installations == [.chain(1, from: .daysAgo(30), to: .daysAgo(10))])
    }

    @Test func `a spare can't be removed`() {
        expectRefused(.notInstalled, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.remove(at: .daysAgo(10), now: .historyNow)
        }
    }

    @Test func `a retired component can't be removed`() {
        expectRefused(.retired, .chain(retired: .daysAgo(5), [.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.remove(at: .daysAgo(1), now: .historyNow)
        }
    }

    @Test func `a removal can't be after now`() {
        expectRefused(.afterNow, .chain([.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.remove(at: .justAfterNow, now: .historyNow)
        }
    }

    @Test func `a removal comes after the installation started`() {
        expectRefused(.endNotAfterStart, .chain([.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.remove(at: .daysAgo(30), now: .historyNow)
        }
    }
}
