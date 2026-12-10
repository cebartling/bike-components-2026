import BikeComponentsCore
import Foundation
import Synchronization

/// The app data `FakeBikeRepository` and `FakeComponentRepository` share, as `AppDataStore`
/// holds both ports' records in one store (ADR-0034): behind one lock, so a bike deletion or a
/// merge changes components in the same step, as the store does in one save.
///
/// Records are kept as stored, so installations can break Core's rules together, and records
/// can wait for their parents to arrive from another device (ADR-0009).
package final class FakeAppData: Sendable {
    struct Records {
        var bikes: [Bike]
        var components: [Component]
        var installations: [Installation]
        var serviceRecords: [ServiceRecord]
    }

    private let records: Mutex<Records>

    package init(
        bikes: [Bike],
        components: [Component],
        installations: [Installation],
        serviceRecords: [ServiceRecord],
    ) {
        records = Mutex(Records(
            bikes: bikes,
            components: components,
            installations: installations,
            serviceRecords: serviceRecords,
        ))
    }

    /// Runs `body` on the records under the lock: one store call and one save.
    func withRecords<T, Failure: Error>(
        _ body: (inout Records) throws(Failure) -> T,
    ) throws(Failure) -> T {
        try records.withLock { (records: inout Records) throws(Failure) -> T in
            try body(&records)
        }
    }
}

extension FakeAppData.Records {
    /// Every stored component as Core reads it.
    func histories() -> [ComponentHistory] {
        components.map(history(of:))
    }

    /// The component with the records the store can read: an installation whose bike hasn't
    /// arrived is skipped, and so are records whose component hasn't (ADR-0034).
    func history(of component: Component) -> ComponentHistory {
        ComponentHistory(
            component: component,
            installations: installations.filter { $0.componentID == component.id && holds(bike: $0.bikeID) },
            serviceRecords: serviceRecords.filter { $0.componentID == component.id },
        )
    }

    func holds(bike id: UUID) -> Bool {
        bikes.contains { $0.id == id }
    }
}
