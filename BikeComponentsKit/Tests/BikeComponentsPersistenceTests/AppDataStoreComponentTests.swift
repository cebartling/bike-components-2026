import BikeComponentsCore
@testable import BikeComponentsPersistence
import Foundation
import SwiftData
import Testing

/// An installation as the store holds it, read through a context of the test's own: its bike
/// and component are `nil` while they haven't arrived (ADR-0009).
private struct StoredInstallation: Equatable {
    let id: UUID?
    let componentID: UUID?
    let bikeID: UUID?
    let start: Date?
    let end: Date?
}

/// Every installation the store holds, by `UUID`, mapped while the reading context is alive.
private func storedInstallations(in container: ModelContainer) throws -> [StoredInstallation] {
    let context = ModelContext(container)
    return try withExtendedLifetime(context) {
        try context.fetch(FetchDescriptor<InstallationRecord>())
            .map { StoredInstallation(
                id: $0.uuid,
                componentID: $0.component?.uuid,
                bikeID: $0.bike?.uuid,
                start: $0.start,
                end: $0.end,
            ) }
            .sorted { ($0.id?.uuidString ?? "") < ($1.id?.uuidString ?? "") }
    }
}

/// How many service records the store holds.
private func storedServiceRecordCount(in container: ModelContainer) throws -> Int {
    try ModelContext(container).fetchCount(FetchDescriptor<ServiceRecordRecord>())
}

/// The SwiftData store's own rules for components; `ComponentRepositoryTests`,
/// `ComponentRepositoryChangeTests` and `BikeRepositoryWithComponentsTests` hold the ones the
/// fakes share. What these check can't be seen through the ports: records waiting for a parent,
/// and installations stored differently from how Core reads them.
struct `App data store with components` {
    /// Merged from two devices: open on bike 1 and on bike 2 after it, so Core reads the first
    /// as ending when the second starts.
    private let merged: [Installation] = [
        .fixture(1, of: .chainID, on: .bike1, from: .daysAgo(100), to: nil),
        .fixture(2, of: .chainID, on: .bike2, from: .daysAgo(50), to: .daysAgo(40)),
    ]

    @Test func `a change keeps installations waiting for their bike`() async throws {
        let waiting = Installation.fixture(1, of: .chainID, on: .bike2, from: .daysAgo(60), to: .daysAgo(40))
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.chainID, .chain)],
            installations: [waiting, .fixture(2, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil)],
            serviceRecords: [],
        )

        _ = try await seeded.store.change(.chainID, .remove(time: .daysAgo(10)), now: .appDataNow)

        #expect(try storedInstallations(in: seeded.container) == [
            StoredInstallation(
                id: waiting.id,
                componentID: .chainID,
                bikeID: nil,
                start: .daysAgo(60),
                end: .daysAgo(40),
            ),
            StoredInstallation(
                id: .numbered(2),
                componentID: .chainID,
                bikeID: .bike1,
                start: .daysAgo(30),
                end: .daysAgo(10),
            ),
        ])
    }

    /// The tyre is a spare, so it isn't deleted with bike 1: it loses its installation there
    /// and keeps the one waiting for bike 2.
    @Test func `deleting a bike keeps other components' installations waiting for their bike`() async throws {
        let waiting = Installation.fixture(2, of: .tyreID, on: .bike2, from: .daysAgo(30), to: nil)
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.tyreID, .tyre)],
            installations: [.fixture(1, of: .tyreID, on: .bike1, from: .daysAgo(50), to: .daysAgo(40)), waiting],
            serviceRecords: [],
        )

        try await seeded.store.delete(.bike1)

        #expect(try storedInstallations(in: seeded.container) == [
            StoredInstallation(id: waiting.id, componentID: .tyreID, bikeID: nil, start: .daysAgo(30), end: nil),
        ])
    }

    /// An installation waiting for bike 2 isn't linked to it in the store, so deleting bike 2,
    /// which this store doesn't hold, can't find it.
    @Test func `deleting a bike that is gone deletes nothing`() async throws {
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.chainID, .chain)],
            installations: [.fixture(1, of: .chainID, on: .bike2, from: .daysAgo(30), to: nil)],
            serviceRecords: [.fixture(2, of: .chainID, on: .daysAgo(10))],
        )

        try await seeded.store.delete(.bike2)

        #expect(try storedInstallations(in: seeded.container).map(\.id) == [.numbered(1)])
        #expect(try storedServiceRecordCount(in: seeded.container) == 1)
        #expect(try await seeded.store.components().map(\.component.id) == [.chainID])
    }

    /// The chain is on bike 1, so it goes with its service record and its installation waiting
    /// for bike 2. The installation on bike 1 whose component hasn't arrived goes too: it is on
    /// the bike.
    @Test func `deleting a bike leaves no record of what was deleted with it`() async throws {
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.chainID, .chain)],
            installations: [
                .fixture(1, of: .chainID, on: .bike2, from: .daysAgo(60), to: .daysAgo(40)),
                .fixture(2, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil),
                .fixture(3, of: .tyreID, on: .bike1, from: .daysAgo(30), to: nil),
            ],
            serviceRecords: [.fixture(4, of: .chainID, on: .daysAgo(10))],
        )

        try await seeded.store.delete(.bike1)

        #expect(try storedInstallations(in: seeded.container).isEmpty)
        #expect(try storedServiceRecordCount(in: seeded.container) == 0)
    }

    @Test func `deleting a component leaves no record of it`() async throws {
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1)],
            components: [.fixture(.chainID, .chain)],
            installations: [
                .fixture(1, of: .chainID, on: .bike2, from: .daysAgo(60), to: .daysAgo(40)),
                .fixture(2, of: .chainID, on: .bike1, from: .daysAgo(30), to: nil),
            ],
            serviceRecords: [.fixture(3, of: .chainID, on: .daysAgo(10))],
        )

        try await seeded.store.deleteComponent(.chainID)

        #expect(try storedInstallations(in: seeded.container).isEmpty)
        #expect(try storedServiceRecordCount(in: seeded.container) == 0)
    }

    /// An installation whose component hasn't arrived is still on the loser, and moves with the
    /// others, so it isn't left without a bike when the loser is deleted.
    @Test func `a merge moves the loser's installations whose component hasn't arrived`() async throws {
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1, gearID: "b1"), .fixture(.bike2, gearID: "b1")],
            components: [],
            installations: [.fixture(1, of: .chainID, on: .bike2, from: .daysAgo(30), to: nil)],
            serviceRecords: [],
        )

        try await seeded.store.merge([BikeMerge(winner: .bike1, losers: [.bike2])])

        #expect(try storedInstallations(in: seeded.container).map(\.bikeID) == [.bike1])
    }

    /// Whatever the change, it writes the end Core read for the first installation, so the store
    /// reads back the history it returned (#83 step 3).
    @Test(arguments: [
        ComponentChange.edit(.fixture(.chainID, .chain, name: "Race chain")),
        .addServiceRecord(date: .daysAgo(5), notes: nil),
    ])
    func `a change writes the installations Core read differently from the ones stored`(
        change: ComponentChange,
    ) async throws {
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [.fixture(.chainID, .chain)],
            installations: merged,
            serviceRecords: [],
        )

        _ = try await seeded.store.change(.chainID, change, now: .appDataNow)

        #expect(try storedInstallations(in: seeded.container).map(\.end) == [.daysAgo(50), .daysAgo(40)])
    }

    /// Core reads the chain as a spare, so a removal is refused, and the first installation's
    /// end stays as stored.
    @Test func `a refused change writes nothing, not even a repair`() async throws {
        let seeded = try inMemoryStore(
            bikes: [.fixture(.bike1), .fixture(.bike2)],
            components: [.fixture(.chainID, .chain)],
            installations: merged,
            serviceRecords: [],
        )

        let outcome = try await seeded.store.change(.chainID, .remove(time: .daysAgo(10)), now: .appDataNow)

        #expect(outcome == .refused(.notInstalled))
        #expect(try storedInstallations(in: seeded.container).map(\.end) == [nil, .daysAgo(40)])
    }

    /// Components are read before anything is written, so an unreadable one leaves nothing
    /// pending in the context for the next save to carry (ADR-0007). Adding a spare saves.
    @Test func `an unreadable component fails a bike delete or a change with nothing to save`() async throws {
        let seeded = try inMemoryStore { context in
            ChainRecords(in: context).installation.start = nil
        }
        let unreadable = RepositoryError.unreadableRecord(detail: "InstallationRecord without a start")

        await #expect(throws: unreadable) {
            try await seeded.store.delete(.bike1)
        }
        await #expect(throws: unreadable) {
            try await seeded.store.change(.chainID, .edit(.fixture(.chainID, .chain, name: "Edited")), now: .appDataNow)
        }
        _ = try await seeded.store.add(.fixture(.fixture(.tyreID, .tyre)))

        #expect(try storedInstallations(in: seeded.container) == [
            StoredInstallation(id: .numbered(1), componentID: .chainID, bikeID: .bike1, start: nil, end: nil),
        ])
    }

    /// ADR-0018: intervals are typed in km or mi, the units the store keeps. Another would be
    /// stored as a unit it can't read back, so the write fails before it changes anything, and
    /// nothing of it is left in the context for a later save.
    @Test func `a distance in a unit the store doesn't keep fails the write and writes nothing`() async throws {
        let store = try inMemoryStore(with: [])
        let interval = try #require(ServiceInterval(
            distance: Measurement(value: 3_000_000, unit: .meters),
            rideTime: nil,
            months: nil,
        ))
        func inMeters(_ id: UUID, _ kind: ComponentKind) -> Component {
            Component(
                id: id,
                kind: kind,
                name: "In meters",
                brand: nil,
                model: nil,
                notes: nil,
                purchased: nil,
                retired: nil,
                interval: interval,
            )
        }
        let chain = Component.fixture(.chainID, .chain)
        let failure = RepositoryError.storeFailed(detail: "Store write: a distance in m can't be kept")
        _ = try await store.add(.fixture(chain))

        await #expect(throws: failure) {
            try await store.add(.fixture(inMeters(.tyreID, .tyre)))
        }
        await #expect(throws: failure) {
            try await store.change(.chainID, .edit(inMeters(.chainID, .chain)), now: .appDataNow)
        }

        #expect(try await store.components() == [.fixture(chain)])
    }
}

/// The records of a chain on a bike, with a service record: complete, so none is skipped as
/// waiting for a parent (ADR-0009). Each case below breaks one of them.
private struct ChainRecords {
    let component = ComponentRecord(uuid: .chainID)
    let bike = BikeRecord(uuid: .bike1, gearID: nil, name: nil)
    let installation = InstallationRecord(uuid: .numbered(1), start: .daysAgo(30), end: nil)
    let serviceRecord = ServiceRecordRecord(uuid: .numbered(2), date: .daysAgo(10), notes: nil)

    init(in context: ModelContext) {
        context.insert(component)
        context.insert(bike)
        context.insert(installation)
        context.insert(serviceRecord)
        component.kind = ComponentKind.chain.rawValue
        installation.component = component
        installation.bike = bike
        serviceRecord.component = component
    }
}

/// A component record the store can't make a `Component` of, and the detail reading it throws
/// (ADR-0007).
enum UnreadableComponent: CaseIterable {
    case withoutUUID, withoutKind, unknownKind
    case distanceWithoutUnit, unitWithoutDistance, unknownDistanceUnit, invalidInterval

    var detail: String {
        switch self {
        case .withoutUUID: "ComponentRecord without a uuid"
        case .withoutKind: "ComponentRecord without a kind"
        case .unknownKind: "ComponentRecord with an unknown kind: unicycle"
        case .distanceWithoutUnit, .unitWithoutDistance: "ComponentRecord with a distance missing its value or unit"
        case .unknownDistanceUnit: "ComponentRecord with an unknown distance unit: fur"
        case .invalidInterval: "ComponentRecord with an invalid service interval"
        }
    }

    func seed(_ context: ModelContext) {
        let component = ChainRecords(in: context).component
        switch self {
        case .withoutUUID:
            component.uuid = nil
        case .withoutKind:
            component.kind = nil
        case .unknownKind:
            component.kind = "unicycle"
        case .distanceWithoutUnit:
            component.intervalDistance = 3000
        case .unitWithoutDistance:
            component.intervalDistanceUnit = UnitLength.kilometers.symbol
        case .unknownDistanceUnit:
            component.intervalDistance = 3000
            component.intervalDistanceUnit = UnitLength.furlongs.symbol
        case .invalidInterval:
            component.intervalMonths = 0
        }
    }
}

/// An installation or service record the store can't make a Core value of, and the detail
/// reading it throws (ADR-0007).
enum UnreadableComponentHistory: CaseIterable {
    case installationWithoutUUID, installationWithoutStart, installationOnBikeWithoutUUID
    case serviceRecordWithoutUUID, serviceRecordWithoutDate

    var detail: String {
        switch self {
        case .installationWithoutUUID: "InstallationRecord without a uuid"
        case .installationWithoutStart: "InstallationRecord without a start"
        case .installationOnBikeWithoutUUID: "BikeRecord without a uuid"
        case .serviceRecordWithoutUUID: "ServiceRecordRecord without a uuid"
        case .serviceRecordWithoutDate: "ServiceRecordRecord without a date"
        }
    }

    func seed(_ context: ModelContext) {
        let records = ChainRecords(in: context)
        switch self {
        case .installationWithoutUUID:
            records.installation.uuid = nil
        case .installationWithoutStart:
            records.installation.start = nil
        case .installationOnBikeWithoutUUID:
            records.bike.uuid = nil
        case .serviceRecordWithoutUUID:
            records.serviceRecord.uuid = nil
        case .serviceRecordWithoutDate:
            records.serviceRecord.date = nil
        }
    }
}

struct `Unreadable component records` {
    @Test(arguments: UnreadableComponent.allCases)
    func `reading a component record that can't make a Component throws, naming what is wrong`(
        _ record: UnreadableComponent,
    ) async throws {
        let store = try inMemoryStore(seeding: record.seed).store

        await #expect(throws: RepositoryError.unreadableRecord(detail: record.detail)) {
            try await store.components()
        }
    }

    @Test(arguments: UnreadableComponentHistory.allCases)
    func `reading an installation or service record that can't make a Core value throws, naming what is wrong`(
        _ record: UnreadableComponentHistory,
    ) async throws {
        let store = try inMemoryStore(seeding: record.seed).store

        await #expect(throws: RepositoryError.unreadableRecord(detail: record.detail)) {
            try await store.components()
        }
    }
}
