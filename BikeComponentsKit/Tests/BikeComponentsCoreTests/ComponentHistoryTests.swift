import BikeComponentsCore
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_700_000_000)
private let componentID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
private let bikeA = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
private let bikeB = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!

private func daysAgo(_ days: Double) -> Date {
    now.addingTimeInterval(-days * 24 * 3600)
}

private func uuid(_ number: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
}

private func installation(_ number: Int, on bike: UUID = bikeA, from start: Date, to end: Date?) -> Installation {
    Installation(id: uuid(number), componentID: componentID, bikeID: bike, start: start, end: end)
}

private func history(retired: Date? = nil, _ installations: [Installation]) -> ComponentHistory {
    let chain = Component(
        id: componentID,
        kind: .chain,
        name: nil,
        brand: nil,
        model: nil,
        notes: nil,
        purchased: nil,
        retired: retired,
        interval: nil,
    )
    return ComponentHistory(component: chain, installations: installations, serviceRecords: [])
}

struct `Reading a component's installations` {
    @Test func `installations that keep the rules are read as stored`() {
        let stored = [
            installation(1, from: daysAgo(30), to: daysAgo(20)),
            installation(2, on: bikeB, from: daysAgo(20), to: nil),
        ]

        #expect(history(stored).installations == stored)
    }

    @Test func `installations are read in start order`() {
        let earlier = installation(2, from: daysAgo(30), to: daysAgo(20))
        let later = installation(1, on: bikeB, from: daysAgo(10), to: nil)

        #expect(history([later, earlier]).installations == [earlier, later])
    }

    @Test func `installations starting together are read in UUID order`() {
        let first = installation(1, from: daysAgo(10), to: nil)
        let second = installation(2, on: bikeB, from: daysAgo(10), to: nil)

        #expect(history([second, first]).installations == [
            installation(1, from: daysAgo(10), to: daysAgo(10)),
            second,
        ])
    }

    @Test func `an installation ending after the next one starts is read as ending when it starts`() {
        let stored = [
            installation(1, from: daysAgo(30), to: daysAgo(5)),
            installation(2, on: bikeB, from: daysAgo(10), to: daysAgo(1)),
        ]

        #expect(history(stored).installations == [
            installation(1, from: daysAgo(30), to: daysAgo(10)),
            installation(2, on: bikeB, from: daysAgo(10), to: daysAgo(1)),
        ])
    }

    @Test func `an open installation before another is read as ending when the next one starts`() {
        let stored = [
            installation(1, from: daysAgo(30), to: nil),
            installation(2, on: bikeB, from: daysAgo(10), to: nil),
        ]

        #expect(history(stored).installations == [
            installation(1, from: daysAgo(30), to: daysAgo(10)),
            installation(2, on: bikeB, from: daysAgo(10), to: nil),
        ])
    }

    @Test func `an open installation on a retired component is read as ending at its retirement`() {
        let stored = [installation(1, from: daysAgo(30), to: nil)]

        #expect(history(retired: daysAgo(2), stored).installations == [
            installation(1, from: daysAgo(30), to: daysAgo(2)),
        ])
    }
}
