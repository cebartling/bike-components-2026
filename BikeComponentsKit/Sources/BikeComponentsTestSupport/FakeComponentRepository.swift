import BikeComponentsCore
import Foundation
import Synchronization

/// An in-memory `ComponentRepository` over the app data it shares with a `FakeBikeRepository`
/// (ADR-0034). It records every call and can be told to fail a method every time it is called.
package final class FakeComponentRepository: ComponentRepository {
    package enum Method: Sendable, Hashable {
        case components, add, change, deleteComponent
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
            guard !records.components.contains(where: { $0.id == history.component.id }) else { return .added }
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
            records.write(history)
            return .changed(history)
        }
    }

    package func deleteComponent(_ id: UUID) async throws(RepositoryError) {
        try perform(.deleteComponent) { records in
            records.components.removeAll { $0.id == id }
            records.installations.removeAll { $0.componentID == id }
            records.serviceRecords.removeAll { $0.componentID == id }
        }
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
