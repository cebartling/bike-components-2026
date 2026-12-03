import BikeComponentsCore
import BikeComponentsTestSupport
import Foundation
import Testing

private func id(_ last: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012X", last))!
}

/// ADR-0026, ADR-0030, ADR-0031: linking a cached Strava bike.
struct `Linking a Strava bike` {
    private let stravaBike = StravaBike.fixture(gearID: "b1", name: "Strava name")

    @Test func `a new bike is inserted with the typed name, never Strava's`() async throws {
        let repository = FakeBikeRepository(bikes: [], failures: [:])

        let outcome = try await LinkStravaBike(repository: repository).run(stravaBike, as: .newBike(name: " Gravel "))

        let inserted = try #require(repository.storedBikes.first)
        #expect(outcome == .linked)
        #expect(repository.calls == [.insert])
        #expect(repository.storedBikes.count == 1)
        #expect(inserted.gearID == "b1")
        #expect(inserted.name == "Gravel")
    }

    @Test func `a new bike without a typed name has none`() async throws {
        let repository = FakeBikeRepository(bikes: [], failures: [:])

        _ = try await LinkStravaBike(repository: repository).run(stravaBike, as: .newBike(name: nil))

        #expect(repository.storedBikes.map(\.name) == [nil])
    }

    @Test func `an existing bike gets the gear ID and keeps its stored name`() async throws {
        let repository = FakeBikeRepository(
            bikes: [Bike(id: id(1), gearID: nil, name: "Stored name"), Bike(id: id(2), gearID: nil, name: nil)],
            failures: [:],
        )

        let outcome = try await LinkStravaBike(repository: repository).run(stravaBike, as: .existingBike(id(1)))

        #expect(outcome == .linked)
        #expect(repository.calls == [.bikes, .save])
        #expect(repository.storedBikes == [
            Bike(id: id(1), gearID: "b1", name: "Stored name"),
            Bike(id: id(2), gearID: nil, name: nil),
        ])
    }

    @Test func `an existing bike that is gone is reported, inserting nothing`() async throws {
        let repository = FakeBikeRepository(bikes: [Bike(id: id(2), gearID: nil, name: nil)], failures: [:])

        let outcome = try await LinkStravaBike(repository: repository).run(stravaBike, as: .existingBike(id(1)))

        #expect(outcome == .gone)
        #expect(repository.calls == [.bikes])
        #expect(repository.storedBikes == [Bike(id: id(2), gearID: nil, name: nil)])
    }

    /// No reconciliation (`bikes`, `merge`) and no retry: reconciling keeps the gear ID on its holder.
    @Test(arguments: [
        (LinkTarget.newBike(name: nil), [FakeBikeRepository.Method.insert]),
        (.existingBike(id(1)), [.bikes, .save]),
    ])
    func `a gear ID another bike holds is thrown at once`(
        target: LinkTarget,
        calls: [FakeBikeRepository.Method],
    ) async throws {
        let holder = Bike(id: id(2), gearID: "b1", name: nil)
        let repository = FakeBikeRepository(bikes: [Bike(id: id(1), gearID: nil, name: nil), holder], failures: [:])

        await #expect(throws: RepositoryError.gearIDTaken(heldBy: id(2))) {
            try await LinkStravaBike(repository: repository).run(stravaBike, as: target)
        }

        #expect(repository.calls == calls)
        #expect(repository.storedBikes == [Bike(id: id(1), gearID: nil, name: nil), holder])
    }

    @Test(arguments: [
        (LinkTarget.newBike(name: nil), FakeBikeRepository.Method.insert),
        (.existingBike(id(1)), .bikes),
        (.existingBike(id(1)), .save),
    ])
    func `a failed store call is thrown`(target: LinkTarget, method: FakeBikeRepository.Method) async throws {
        let failure = RepositoryError.storeFailed(detail: "NSCocoaErrorDomain 134030")
        let unlinked = Bike(id: id(1), gearID: nil, name: nil)
        let repository = FakeBikeRepository(bikes: [unlinked], failures: [method: failure])

        await #expect(throws: failure) {
            try await LinkStravaBike(repository: repository).run(stravaBike, as: target)
        }

        #expect(repository.storedBikes == [unlinked])
    }
}
