import BikeComponentsCore
import Foundation
import Testing

/// ADR-0034: when a component's service interval starts.
struct `The interval's start` {
    @Test func `the latest service starts it`() {
        let history = ComponentHistory.chain(
            [.chain(1, from: .daysAgo(30), to: nil)],
            records: [.chain(2, on: .daysAgo(20)), .chain(3, on: .daysAgo(5)), .chain(4, on: .daysAgo(10))],
        )

        #expect(history.intervalStart == .daysAgo(5))
    }

    @Test func `before any service the earliest installation starts it`() {
        let history = ComponentHistory.chain([
            .chain(1, on: .bikeB, from: .daysAgo(10), to: nil),
            .chain(2, from: .daysAgo(30), to: .daysAgo(20)),
        ])

        #expect(history.intervalStart == .daysAgo(30))
    }

    @Test func `a service before the first installation still starts it`() {
        let history = ComponentHistory.chain(
            [.chain(1, from: .daysAgo(30), to: nil)],
            records: [.chain(2, on: .daysAgo(40))],
        )

        #expect(history.intervalStart == .daysAgo(40))
    }

    @Test func `a service starts it on a spare`() {
        #expect(ComponentHistory.chain(records: [.chain(1, on: .daysAgo(5))]).intervalStart == .daysAgo(5))
    }

    @Test func `a component never installed or serviced hasn't started it`() {
        #expect(ComponentHistory.chain().intervalStart == nil)
    }
}
