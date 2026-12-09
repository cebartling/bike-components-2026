import BikeComponentsCore
import Foundation
import Testing

struct `Retiring a component` {
    @Test func `retiring a component on a bike ends its open installation then`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: nil)])

        try history.retire(at: .daysAgo(10), now: .historyNow)

        #expect(history.component.retired == .daysAgo(10))
        #expect(history.installations == [.chain(1, from: .daysAgo(30), to: .daysAgo(10))])
    }

    @Test func `a spare can be retired when its last installation ended`() throws {
        var history = ComponentHistory.chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])

        try history.retire(at: .daysAgo(20), now: .historyNow)

        #expect(history.component.retired == .daysAgo(20))
        #expect(history.installations == [.chain(1, from: .daysAgo(30), to: .daysAgo(20))])
    }

    @Test func `a component never installed can be retired now`() throws {
        var history = ComponentHistory.chain()

        try history.retire(at: .historyNow, now: .historyNow)

        #expect(history.component.retired == .historyNow)
    }

    @Test func `a spare can't be retired before its last installation ended`() {
        expectRefused(.afterRetirement, .chain([.chain(1, from: .daysAgo(30), to: .daysAgo(20))])) {
            try $0.retire(at: .daysAgo(25), now: .historyNow)
        }
    }

    @Test func `a component on a bike is retired after its open installation started`() {
        expectRefused(.endNotAfterStart, .chain([.chain(1, from: .daysAgo(30), to: nil)])) {
            try $0.retire(at: .daysAgo(30), now: .historyNow)
        }
    }

    @Test func `a retired component can't be retired again`() {
        expectRefused(.retired, .chain(retired: .daysAgo(5))) {
            try $0.retire(at: .daysAgo(1), now: .historyNow)
        }
    }

    @Test func `a component can't be retired after now`() {
        expectRefused(.afterNow, .chain()) {
            try $0.retire(at: .justAfterNow, now: .historyNow)
        }
    }
}

struct `A component's service records` {
    @Test func `a service is logged at the date given, with its notes`() throws {
        var history = ComponentHistory.chain()

        try history.addServiceRecord(at: .daysAgo(3), notes: "  Cleaned and lubed\n", now: .historyNow)

        let record = try #require(history.serviceRecords.first)
        #expect(history.serviceRecords == [
            ServiceRecord(id: record.id, componentID: .chainID, date: .daysAgo(3), notes: "Cleaned and lubed"),
        ])
    }

    @Test func `a service can't be dated after now`() {
        expectRefused(.afterNow, .chain()) {
            try $0.addServiceRecord(at: .justAfterNow, notes: nil, now: .historyNow)
        }
    }

    @Test func `a retired component's service can still be logged`() throws {
        var history = ComponentHistory.chain(retired: .daysAgo(5))

        try history.addServiceRecord(at: .daysAgo(1), notes: nil, now: .historyNow)

        #expect(history.serviceRecords.map(\.date) == [.daysAgo(1)])
    }

    @Test func `a service record's date and notes can be changed`() throws {
        var history = ComponentHistory.chain(records: [
            .chain(1, on: .daysAgo(20)),
            .chain(2, on: .daysAgo(10), notes: "Old notes"),
        ])

        try history.editServiceRecord(.numbered(2), date: .daysAgo(8), notes: "New notes", now: .historyNow)

        #expect(history.serviceRecords == [
            .chain(1, on: .daysAgo(20)),
            .chain(2, on: .daysAgo(8), notes: "New notes"),
        ])
    }

    @Test func `a service record can't be dated after now`() {
        expectRefused(.afterNow, .chain(records: [.chain(1, on: .daysAgo(10))])) {
            try $0.editServiceRecord(.numbered(1), date: .justAfterNow, notes: nil, now: .historyNow)
        }
    }

    @Test func `a gone service record can't be changed`() {
        expectRefused(.serviceRecordGone, .chain(records: [.chain(1, on: .daysAgo(10))])) {
            try $0.editServiceRecord(.numbered(9), date: .daysAgo(8), notes: nil, now: .historyNow)
        }
    }

    @Test func `deleting a service record removes it`() {
        var history = ComponentHistory.chain(records: [.chain(1, on: .daysAgo(20)), .chain(2, on: .daysAgo(10))])

        history.deleteServiceRecord(.numbered(1))

        #expect(history.serviceRecords == [.chain(2, on: .daysAgo(10))])
    }

    @Test func `deleting a gone service record changes nothing`() {
        let history = ComponentHistory.chain(records: [.chain(1, on: .daysAgo(10))])
        var changed = history

        changed.deleteServiceRecord(.numbered(9))

        #expect(changed == history)
    }
}
