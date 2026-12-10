import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `ComponentRepository` over the app data it shares with a `FakeBikeRepository`
/// (ADR-0034). It records every call and can be told to fail a method every time it is called.
package final class FakeComponentRepository: ComponentRepository {
    package enum Method: Sendable, Hashable {
        case components, add, change, delete
    }

    private let data: FakeAppData
    private let failures: [Method: RepositoryError]
    private let recordedCalls = Mutex<[Method]>([])

    package init(data: FakeAppData, failures: [Method: RepositoryError]) {
        self.data = data
        self.failures = failures
    }

    /// Every call, in order, including the ones that failed.
    package var calls: [Method] {
        recordedCalls.withLock { $0 }
    }

    package func components() async throws(RepositoryError) -> [ComponentHistory] {
        try perform(.components) { $0.histories() }
    }

    package func add(_ history: ComponentHistory) async throws(RepositoryError) -> ComponentAddOutcome {
        try perform(.add) { records in
            guard history.installations.allSatisfy({ records.holds(bike: $0.bikeID) }) else { return .bikeGone }
            records.components.append(history.component)
            records.installations += history.installations
            records.serviceRecords += history.serviceRecords
            return .added
        }
    }

    package func change(
        _ id: UUID,
        _ change: ComponentChange,
        now: Date,
    ) async throws(RepositoryError) -> ComponentChangeOutcome {
        try perform(.change) { records in
            guard let component = records.components.first(where: { $0.id == id }) else { return .componentGone }
            if let bikeID = change.targetBikeID, !records.holds(bike: bikeID) {
                return .bikeGone
            }
            var history = records.history(of: component)
            do throws(ComponentRuleError) {
                try history.apply(change, now: now)
            } catch {
                return .refused(error)
            }
            Self.write(history, to: &records)
            return .changed(history)
        }
    }

    package func delete(_ id: UUID) async throws(RepositoryError) {
        try perform(.delete) { records in
            records.components.removeAll { $0.id == id }
            records.installations.removeAll { $0.componentID == id }
            records.serviceRecords.removeAll { $0.componentID == id }
        }
    }

    /// Writes `history` over the component's records, so the store reads it back as it is:
    /// the component's fields, and its readable installations and service records replaced by
    /// the history's, which repairs those Core read differently (#83 step 3). Installations
    /// waiting for their bike stay (ADR-0009).
    private static func write(_ history: ComponentHistory, to records: inout FakeAppData.Records) {
        let id = history.component.id
        // Every component with the UUID, like the store, which updates every record holding it.
        records.components = records.components.map { $0.id == id ? history.component : $0 }
        let bikes = records.bikes
        records.installations.removeAll { installation in
            installation.componentID == id && bikes.contains { $0.id == installation.bikeID }
        }
        records.installations += history.installations
        records.serviceRecords.removeAll { $0.componentID == id }
        records.serviceRecords += history.serviceRecords
    }

    private func perform<T>(
        _ method: Method,
        _ body: (inout FakeAppData.Records) throws(RepositoryError) -> T,
    ) throws(RepositoryError) -> T {
        recordedCalls.withLock { $0.append(method) }
        if let failure = failures[method] {
            throw failure
        }
        return try data.withRecords(body)
    }
}
