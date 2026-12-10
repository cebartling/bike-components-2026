import BikeComponentsCore
import Foundation
import Testing

// A chain, two bikes and a fixed time for the component history's tests. Static members, so
// they don't clash with other files' private helpers of the same names.

extension Date {
    /// The fixed time the component history's tests run at.
    static let historyNow = Date(timeIntervalSince1970: 1_700_000_000)
    static let justAfterNow = historyNow.addingTimeInterval(1)

    /// `days` before `historyNow`.
    static func daysAgo(_ days: Double) -> Date {
        historyNow.addingTimeInterval(-days * 24 * 3600)
    }
}

extension UUID {
    static let chainID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
    static let bikeA = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    static let bikeB = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!

    /// A `UUID` ending in `number`, for installations and service records.
    static func numbered(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
    }
}

extension Installation {
    /// An installation of the chain, numbered so a test knows its `UUID`.
    static func chain(_ number: Int, on bike: UUID = .bikeA, from start: Date, to end: Date?) -> Installation {
        Installation(id: .numbered(number), componentID: .chainID, bikeID: bike, start: start, end: end)
    }
}

extension ServiceRecord {
    /// A service record of the chain, numbered so a test knows its `UUID`.
    static func chain(_ number: Int, on date: Date, notes: String? = nil) -> ServiceRecord {
        ServiceRecord(id: .numbered(number), componentID: .chainID, date: date, notes: notes)
    }
}

extension ComponentHistory {
    /// The chain's history, retired or not, tracked or not, with its installations as Core reads them.
    static func chain(
        retired: Date? = nil,
        interval: ServiceInterval? = nil,
        _ installations: [Installation] = [],
        records: [ServiceRecord] = [],
    ) -> ComponentHistory {
        let chain = Component(
            id: .chainID,
            kind: .chain,
            name: nil,
            brand: nil,
            model: nil,
            notes: nil,
            purchased: nil,
            retired: retired,
            interval: interval,
        )
        return ComponentHistory(component: chain, installations: installations, serviceRecords: records)
    }
}

/// Checks that `change` is refused with `error` and leaves `history` as it was.
func expectRefused(
    _ error: ComponentRuleError,
    _ history: ComponentHistory,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ change: (inout ComponentHistory) throws -> Void,
) {
    var changed = history
    #expect(throws: error, sourceLocation: sourceLocation) { try change(&changed) }
    #expect(changed == history, sourceLocation: sourceLocation)
}
