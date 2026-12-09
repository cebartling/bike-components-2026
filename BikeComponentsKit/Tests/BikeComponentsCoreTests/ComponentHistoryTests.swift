import BikeComponentsCore
import Foundation
import Testing

struct `Reading a component's installations` {
    @Test func `installations that keep the rules are read as stored`() {
        let stored: [Installation] = [
            .chain(1, from: .daysAgo(30), to: .daysAgo(20)),
            .chain(2, on: .bikeB, from: .daysAgo(20), to: nil),
        ]

        #expect(ComponentHistory.chain(stored).installations == stored)
    }

    @Test func `installations are read in start order`() {
        let earlier = Installation.chain(2, from: .daysAgo(30), to: .daysAgo(20))
        let later = Installation.chain(1, on: .bikeB, from: .daysAgo(10), to: nil)

        #expect(ComponentHistory.chain([later, earlier]).installations == [earlier, later])
    }

    @Test func `installations starting together are read in UUID order`() {
        let stored: [Installation] = [
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
            .chain(1, from: .daysAgo(10), to: nil),
        ]

        #expect(ComponentHistory.chain(stored).installations == [
            .chain(1, from: .daysAgo(10), to: .daysAgo(10)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])
    }

    @Test func `an installation ending after the next one starts is read as ending when it starts`() {
        let stored: [Installation] = [
            .chain(1, from: .daysAgo(30), to: .daysAgo(5)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: .daysAgo(1)),
        ]

        #expect(ComponentHistory.chain(stored).installations == [
            .chain(1, from: .daysAgo(30), to: .daysAgo(10)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: .daysAgo(1)),
        ])
    }

    @Test func `an open installation before another is read as ending when the next one starts`() {
        let stored: [Installation] = [
            .chain(1, from: .daysAgo(30), to: nil),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ]

        #expect(ComponentHistory.chain(stored).installations == [
            .chain(1, from: .daysAgo(30), to: .daysAgo(10)),
            .chain(2, on: .bikeB, from: .daysAgo(10), to: nil),
        ])
    }

    @Test func `an open installation on a retired component is read as ending at its retirement`() {
        let stored: [Installation] = [.chain(1, from: .daysAgo(30), to: nil)]

        #expect(ComponentHistory.chain(retired: .daysAgo(2), stored).installations == [
            .chain(1, from: .daysAgo(30), to: .daysAgo(2)),
        ])
    }

    /// Moved on one device and retired on another, before the move. Editing or deleting it repairs it.
    @Test func `an open installation starting after its component's retirement is read as ending before it starts`() {
        let stored: [Installation] = [
            .chain(1, from: .daysAgo(30), to: .daysAgo(10)),
            .chain(2, on: .bikeB, from: .daysAgo(3), to: nil),
        ]

        #expect(ComponentHistory.chain(retired: .daysAgo(5), stored).installations == [
            .chain(1, from: .daysAgo(30), to: .daysAgo(10)),
            .chain(2, on: .bikeB, from: .daysAgo(3), to: .daysAgo(5)),
        ])
    }

    @Test func `a closed installation ending after its component's retirement is read as stored`() {
        let stored: [Installation] = [.chain(1, from: .daysAgo(30), to: .daysAgo(2))]

        #expect(ComponentHistory.chain(retired: .daysAgo(5), stored).installations == stored)
    }

    @Test func `an open installation before another on a retired component ends when the next one starts`() {
        let stored: [Installation] = [
            .chain(1, from: .daysAgo(30), to: nil),
            .chain(2, on: .bikeB, from: .daysAgo(3), to: .daysAgo(1)),
        ]

        #expect(ComponentHistory.chain(retired: .daysAgo(5), stored).installations == [
            .chain(1, from: .daysAgo(30), to: .daysAgo(3)),
            .chain(2, on: .bikeB, from: .daysAgo(3), to: .daysAgo(1)),
        ])
    }
}
