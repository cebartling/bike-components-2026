import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private let noon = Date(timeIntervalSince1970: 1_700_000_000)

private func at(_ secondsBeforeNoon: Double) -> Date {
    noon.addingTimeInterval(-secondsBeforeNoon)
}

struct `Activity pages` {
    @Test func `the next cursor is one second after the page's oldest start`() throws {
        let page = try ActivityPage(
            activities: [.fixture(id: "1", start: at(10)), .fixture(id: "2", start: at(70))],
            before: nil,
        )

        #expect(page.nextBefore == at(70).addingTimeInterval(1))
    }

    @Test func `the next cursor is whole seconds, even after a fractional start`() throws {
        // Strava's `before` is whole epoch seconds.
        let page = try ActivityPage(
            activities: [.fixture(start: Date(timeIntervalSince1970: 1_700_000_000.6))],
            before: nil,
        )

        #expect(page.nextBefore == Date(timeIntervalSince1970: 1_700_000_001))
    }

    @Test func `an empty page has no next cursor`() throws {
        let page = try ActivityPage(activities: [], before: nil)

        #expect(page.nextBefore == nil)
    }

    @Test func `the rides are the cycling activities, in order`() throws {
        let page = try ActivityPage(
            activities: [
                .fixture(id: "1", sportType: "Ride", start: at(10)),
                .fixture(id: "2", sportType: "Run", start: at(20)),
                .fixture(id: "3", sportType: nil, start: at(30)),
                .fixture(id: "4", sportType: "GravelRide", start: at(40)),
            ],
            before: nil,
        )

        #expect(page.rides.map(\.id) == ["1", "4"])
    }

    @Test func `a page with no cycling activity still moves the cursor`() throws {
        let page = try ActivityPage(
            activities: [.fixture(sportType: "Run", start: at(10)), .fixture(sportType: "Swim", start: at(50))],
            before: nil,
        )

        #expect(page.rides.isEmpty)
        #expect(page.nextBefore == at(50).addingTimeInterval(1))
    }

    @Test func `activities that share a start second are accepted`() throws {
        let page = try ActivityPage(
            activities: [.fixture(id: "1", start: at(10)), .fixture(id: "2", start: at(10))],
            before: nil,
        )

        #expect(page.activities.count == 2)
    }

    @Test func `a page that is not sorted newest first is unreadable`() {
        #expect(throws: SourceError.unreadableResponse(detail: "GET /athlete/activities: not sorted newest first")) {
            try ActivityPage(
                activities: [.fixture(id: "1", start: at(70)), .fixture(id: "2", start: at(10))],
                before: nil,
            )
        }
    }

    @Test(arguments: [0.0, 5.0])
    func `an activity at or after the requested before is unreadable`(secondsAfter: Double) {
        let before = at(100)
        let unreadable = SourceError.unreadableResponse(detail: "GET /athlete/activities: start not before the cursor")

        #expect(throws: unreadable) {
            try ActivityPage(
                activities: [.fixture(start: before.addingTimeInterval(secondsAfter))],
                before: before,
            )
        }
    }

    @Test func `an activity one second before the requested before is accepted`() throws {
        let before = at(100)

        let page = try ActivityPage(activities: [.fixture(start: before.addingTimeInterval(-1))], before: before)

        #expect(page.activities.count == 1)
    }
}

/// The cursor rule makes a page's `before` one second after the previous page's oldest start,
/// so these use `before: at(99)` for a previous oldest start of `at(100)`.
struct `The end of a sync` {
    @Test func `an empty page ends it`() throws {
        let page = try ActivityPage(activities: [], before: at(99))

        #expect(page.endsSync)
    }

    @Test func `an empty first page ends it`() throws {
        let page = try ActivityPage(activities: [], before: nil)

        #expect(page.endsSync)
    }

    @Test func `a first page with activities doesn't end it`() throws {
        let page = try ActivityPage(activities: [.fixture(start: at(10))], before: nil)

        #expect(!page.endsSync)
    }

    @Test func `a short page with older activities doesn't end it`() throws {
        let page = try ActivityPage(activities: [.fixture(start: at(200))], before: at(99))

        #expect(!page.endsSync)
    }

    @Test func `a page holding only the second before its cursor ends it, with no previous page needed`() throws {
        // The first page after a resume has only its saved `before` to go on.
        let page = try ActivityPage(
            activities: [.fixture(id: "1", start: at(100)), .fixture(id: "2", start: at(100))],
            before: at(99),
        )

        #expect(page.endsSync)
        #expect(page.nextBefore == page.before)
    }

    @Test func `a page that adds one older activity to the overlap doesn't end it`() throws {
        let page = try ActivityPage(
            activities: [.fixture(id: "1", start: at(100)), .fixture(id: "2", start: at(101))],
            before: at(99),
        )

        #expect(!page.endsSync)
    }
}
