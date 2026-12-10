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

    /// Writes `history` over the component's records, so the store reads it back as it is:
    /// the component's fields, and its readable installations and service records replaced by
    /// the history's, which repairs those Core read differently (#83 step 3). Installations
    /// waiting for their bike stay (ADR-0009).
    mutating func write(_ history: ComponentHistory) {
        let id = history.component.id
        // Every component with the UUID, like the store, which updates every record holding it.
        components = components.map { $0.id == id ? history.component : $0 }
        let bikes = bikes
        installations.removeAll { installation in
            installation.componentID == id && bikes.contains { $0.id == installation.bikeID }
        }
        installations += history.installations
        serviceRecords.removeAll { $0.componentID == id }
        serviceRecords += history.serviceRecords
    }
}
