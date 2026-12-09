import BikeComponentsCore
import Foundation
import Testing

struct `Editing an installation` {
    @Test func `an open installation can't precede a zero length installation from a merge`() {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(10), to: .daysAgo(5)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: .daysAgo(5)),
        ])

        expectRefused(.overlaps, history) {
            try $0.editInstallation(.numbered(2), start: .daysAgo(20), end: nil, now: .historyNow)
        }
    }

    @Test func `opening at a tied start respects UUID order`() throws {
        var history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(10), to: .daysAgo(5)),
            .chain(2, from: .daysAgo(10), to: .daysAgo(5)),
            .chain(3, from: .daysAgo(10), to: .daysAgo(5)),
        ])
        history.deleteInstallation(.numbered(3))

        expectRefused(.overlaps, history) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(10), end: nil, now: .historyNow)
        }
        try history.editInstallation(.numbered(2), start: .daysAgo(10), end: nil, now: .historyNow)

        #expect(history.installations.last?.end == nil)
        #expect(ComponentHistory.chain(history.installations) == history)
    }

    @Test func `a closed installation can't enclose a zero length installation from a merge`() {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: .daysAgo(10)),
        ])

        expectRefused(.overlaps, history) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(30), end: .daysAgo(5), now: .historyNow)
        }
    }

    @Test func `a closed installation tied with a zero length installation respects UUID order`() throws {
        var history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: .daysAgo(10)),
            .chain(3, from: .daysAgo(40), to: .daysAgo(35)),
        ])

        expectRefused(.overlaps, history) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(10), end: .daysAgo(5), now: .historyNow)
        }
        try history.editInstallation(.numbered(3), start: .daysAgo(10), end: .daysAgo(5), now: .historyNow)

        #expect(history.installations.last == .chain(3, from: .daysAgo(10), to: .daysAgo(5)))
        #expect(ComponentHistory.chain(history.installations) == history)
    }

    @Test func `an installation's start and end can be changed`() throws {
        var history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])

        try history.editInstallation(.numbered(1), start: .daysAgo(40), end: .daysAgo(15), now: .historyNow)

        #expect(history.installations == [
            .chain(1, from: .daysAgo(40), to: .daysAgo(15)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])
    }

    @Test func `the open installation can be backdated`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(10), to: nil)])

        try history.editInstallation(.numbered(1), start: .daysAgo(400), end: nil, now: .historyNow)

        #expect(history.installations == [.chain(1, from: .daysAgo(400), to: nil)])
    }

    @Test func `the latest installation can be opened again, putting the component back on its bike`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])

        try history.editInstallation(.numbered(1), start: .daysAgo(30), end: nil, now: .historyNow)

        #expect(history.installations == [.chain(1, from: .daysAgo(30), to: nil)])
    }

    @Test func `an installation moved before another is kept in start order`() throws {
        var history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: .daysAgo(5)),
        ])

        try history.editInstallation(.numbered(2), start: .daysAgo(50), end: .daysAgo(40), now: .historyNow)

        #expect(history.installations == [
            .chain(2, on: .bikeB, from: .daysAgo(50), to: .daysAgo(40)),
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
        ])
    }

    @Test func `an installation can't overlap another`() {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])

        expectRefused(.overlaps, history) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(30), end: .daysAgo(5), now: .historyNow)
        }
    }

    @Test func `an earlier installation can't be opened, since only the latest can be open`() {
        let history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: .daysAgo(5)),
        ])

        expectRefused(.overlaps, history) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(30), end: nil, now: .historyNow)
        }
    }

    @Test func `an installation ends after it starts`() {
        expectRefused(.endNotAfterStart, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(20), end: .daysAgo(20), now: .historyNow)
        }
    }

    @Test(arguments: [
        (Date.justAfterNow, nil),
        (.daysAgo(30), .justAfterNow),
    ] as [(Date, Date?)])
    func `an installation can't start or end after now`(start: Date, end: Date?) {
        expectRefused(.afterNow, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.editInstallation(.numbered(1), start: start, end: end, now: .historyNow)
        }
    }

    @Test func `a gone installation can't be edited`() {
        expectRefused(.installationGone, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.editInstallation(.numbered(9), start: .daysAgo(30), end: .daysAgo(25), now: .historyNow)
        }
    }

    @Test func `a retired component's installation can be edited up to its retirement`() throws {
        var history = ComponentHistory.chain(retired: .daysAgo(5), [.chain(1, from: .daysAgo(30), to: .daysAgo(10))])

        try history.editInstallation(.numbered(1), start: .daysAgo(40), end: .daysAgo(5), now: .historyNow)

        #expect(history.installations == [.chain(1, from: .daysAgo(40), to: .daysAgo(5))])
    }

    @Test func `an installation read as ending before it starts is repaired by editing it`() throws {
        var history = ComponentHistory.chain(retired: .daysAgo(5), [.chain(1, from: .daysAgo(3), to: nil)])

        try history.editInstallation(.numbered(1), start: .daysAgo(8), end: .daysAgo(5), now: .historyNow)

        #expect(history.installations == [.chain(1, from: .daysAgo(8), to: .daysAgo(5))])
    }

    @Test func `a retired component's installation can't end after its retirement`() {
        let history = ComponentHistory.chain(retired: .daysAgo(5), [.chain(1, from: .daysAgo(30), to: .daysAgo(10))])

        expectRefused(.afterRetirement, history) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(30), end: .daysAgo(2), now: .historyNow)
        }
    }

    @Test func `a retired component's installation can't be opened again`() {
        let history = ComponentHistory.chain(retired: .daysAgo(5), [.chain(1, from: .daysAgo(30), to: .daysAgo(10))])

        expectRefused(.retired, history) {
            try $0.editInstallation(.numbered(1), start: .daysAgo(30), end: nil, now: .historyNow)
        }
    }
}

struct `Deleting an installation` {
    @Test func `deleting an installation removes it`() {
        var history = ComponentHistory.chain([
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])

        history.deleteInstallation(.numbered(2))

        #expect(history.installations == [.chain(1, from: .daysAgo(30), to: .daysAgo(20))])
    }

    @Test func `deleting a gone installation changes nothing`() {
        let history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])
        var changed = history

        changed.deleteInstallation(.numbered(9))

        #expect(changed == history)
    }
}
