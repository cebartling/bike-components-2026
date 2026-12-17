import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

private func id(_ number: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
}

/// A cache holding `stravaBikes`, from a sync that completed an hour ago.
private func syncedCache(_ stravaBikes: [StravaBike]) -> FakeStravaCache {
    var snapshot = StravaSnapshot.empty
    snapshot.saveBikes(stravaBikes, seenBy: ago(hour))
    snapshot.completeSync(startedAt: ago(hour))
    return FakeStravaCache(snapshot: snapshot, failures: [:])
}

private func model(_ fakes: Fakes) -> RootModel {
    fakes.rootModel(syncModel: fakes.model())
}

struct `Root screen` {
    @Test func `the sidebar lists bikes by the name shown, unnamed bikes last`() async {
        var fakes = Fakes()
        fakes.cache = syncedCache([.fixture(gearID: "b1", name: "Road")])
        fakes.bikeRepository = FakeBikeRepository(bikes: [
            Bike(id: id(1), gearID: nil, name: nil),
            Bike(id: id(2), gearID: nil, name: "bike 10"),
            Bike(id: id(3), gearID: "b9", name: nil),
            Bike(id: id(4), gearID: "b1", name: nil),
            Bike(id: id(5), gearID: nil, name: "Bike 2"),
        ], failures: [:])
        let model = model(fakes)

        await model.load()

        #expect(model.bikes == .shown([
            RootModel.SidebarBike(id: id(5), name: .named("Bike 2")),
            RootModel.SidebarBike(id: id(2), name: .named("bike 10")),
            RootModel.SidebarBike(id: id(4), name: .named("Road")),
            RootModel.SidebarBike(id: id(1), name: .unnamed(.unlinked)),
            RootModel.SidebarBike(id: id(3), name: .unnamed(.notInBikeList)),
        ]))
    }

    @Test func `bikes with the same name are ordered by UUID`() async {
        var fakes = Fakes()
        fakes.bikeRepository = FakeBikeRepository(bikes: [
            Bike(id: id(2), gearID: nil, name: "Gravel"),
            Bike(id: id(1), gearID: nil, name: "gravel"),
        ], failures: [:])
        let model = model(fakes)

        await model.load()

        #expect(model.bikes == .shown([
            RootModel.SidebarBike(id: id(1), name: .named("gravel")),
            RootModel.SidebarBike(id: id(2), name: .named("Gravel")),
        ]))
    }

    @Test func `a store that can't be read fails the load`() async {
        var fakes = Fakes()
        fakes.bikeRepository = FakeBikeRepository(bikes: [], failures: [.bikes: .storeFailed(detail: "Fetch: X 1")])
        let model = model(fakes)

        await model.load()

        #expect(model.bikes == .failed(.storeFailed(detail: "Fetch: X 1")))
    }

    @Test func `a cache that can't be read fails the load`() async {
        var fakes = Fakes()
        fakes.cache = FakeStravaCache(snapshot: .empty, failures: [.load: .storeFailed(detail: "Cache read: X 1")])
        let model = model(fakes)

        await model.load()

        #expect(model.bikes == .failed(.storeFailed(detail: "Cache read: X 1")))
    }

    @Test func `nothing is selected until the user selects`() async {
        var fakes = Fakes()
        fakes.bikeRepository = FakeBikeRepository(bikes: [Bike(id: id(1), gearID: nil, name: "Road")], failures: [:])
        let model = model(fakes)

        await model.load()

        #expect(model.selection == nil)
        #expect(model.detail == nil)
    }

    @Test func `selecting the Strava entry builds the Strava screen`() {
        let model = model(Fakes())

        model.selection = .strava

        guard case .strava = model.detail else {
            Issue.record("Expected the Strava screen, got \(String(describing: model.detail))")
            return
        }
    }

    @Test func `selecting Spares & retired builds its screen`() {
        let model = model(Fakes())

        model.selection = .spares

        guard case .spares = model.detail else {
            Issue.record("Expected the Spares & retired screen, got \(String(describing: model.detail))")
            return
        }
    }

    @Test func `selecting a bike shows that bike`() {
        let model = model(Fakes())

        model.selection = .bike(id(1))

        guard case let .bike(bikeModel) = model.detail else {
            Issue.record("Expected bike 1, got \(String(describing: model.detail))")
            return
        }
        #expect(bikeModel.id == id(1))
    }

    @Test func `clearing the selection clears the detail`() {
        let model = model(Fakes())
        model.selection = .strava

        model.selection = nil

        #expect(model.detail == nil)
    }

    @Test func `selecting the same entry again keeps its screen`() {
        let model = model(Fakes())
        model.selection = .strava
        guard case let .strava(first) = model.detail else {
            Issue.record("Expected the Strava screen, got \(String(describing: model.detail))")
            return
        }

        model.selection = .strava

        guard case let .strava(second) = model.detail else {
            Issue.record("Expected the Strava screen, got \(String(describing: model.detail))")
            return
        }
        #expect(first === second)
    }

    @Test func `selecting another entry builds a new screen`() {
        let model = model(Fakes())
        model.selection = .strava

        model.selection = .bike(id(1))

        guard case let .bike(bikeModel) = model.detail else {
            Issue.record("Expected bike 1, got \(String(describing: model.detail))")
            return
        }
        #expect(bikeModel.id == id(1))
    }

    @Test func `nothing is pushed until the user pushes a screen`() {
        let model = model(Fakes())

        model.selection = .spares

        #expect(model.path.isEmpty)
    }

    @Test func `selecting another entry clears the path`() {
        let model = model(Fakes())
        model.selection = .spares
        model.path = [.component(id(5))]

        model.selection = .bike(id(1))

        #expect(model.path.isEmpty)
    }

    @Test func `selecting the same entry again keeps the path`() {
        let model = model(Fakes())
        model.selection = .spares
        model.path = [.component(id(5))]

        model.selection = .spares

        #expect(model.path == [.component(id(5))])
    }

    @Test func `a reload that finds the selected bike gone clears the path`() async {
        let model = model(Fakes())
        model.selection = .bike(id(1))
        model.path = [.component(id(5))]

        await model.load()

        #expect(model.path.isEmpty)
    }

    @Test func `a component's route shows that component`() {
        let model = model(Fakes())

        #expect(model.makeComponentModel(id(5)).id == id(5))
    }

    @Test func `a reload that finds the selected bike gone clears the selection`() async {
        let fakes = Fakes()
        let model = model(fakes)
        model.selection = .bike(id(1))

        await model.load()

        #expect(model.selection == nil)
        #expect(model.detail == nil)
    }

    @Test func `a reload that finds the selected bike keeps the selection`() async {
        var fakes = Fakes()
        fakes.bikeRepository = FakeBikeRepository(bikes: [Bike(id: id(1), gearID: nil, name: "Road")], failures: [:])
        let model = model(fakes)
        model.selection = .bike(id(1))

        await model.load()

        #expect(model.selection == .bike(id(1)))
    }

    @Test func `a failed reload keeps the selection`() async {
        var fakes = Fakes()
        fakes.bikeRepository = FakeBikeRepository(bikes: [], failures: [.bikes: .storeFailed(detail: "Fetch: X 1")])
        let model = model(fakes)
        model.selection = .bike(id(1))

        await model.load()

        #expect(model.selection == .bike(id(1)))
    }

    @Test(arguments: [RootModel.Selection.strava, .spares])
    func `a reload keeps a fixed entry selected`(_ entry: RootModel.Selection) async {
        let model = model(Fakes())
        model.selection = entry

        await model.load()

        #expect(model.selection == entry)
    }

    @Test func `the detail's saved writes are counted for the sidebar's reload`() async {
        var fakes = Fakes()
        fakes.bikeRepository = FakeBikeRepository(bikes: [Bike(id: id(1), gearID: nil, name: "Road")], failures: [:])
        let model = model(fakes)
        #expect(model.detailSavedChanges == 0)
        model.selection = .bike(id(1))
        guard case let .bike(bikeModel) = model.detail else {
            Issue.record("Expected bike 1, got \(String(describing: model.detail))")
            return
        }

        await bikeModel.rename(to: "Commuter")

        #expect(model.detailSavedChanges == 1)
    }

    @Test func `deleting the selected bike clears the selection on the sidebar's reload`() async {
        var fakes = Fakes()
        fakes.bikeRepository = FakeBikeRepository(bikes: [Bike(id: id(1), gearID: nil, name: "Road")], failures: [:])
        let model = model(fakes)
        await model.load()
        model.selection = .bike(id(1))
        guard case let .bike(bikeModel) = model.detail else {
            Issue.record("Expected bike 1, got \(String(describing: model.detail))")
            return
        }

        await bikeModel.delete()
        await model.load()

        #expect(model.bikes == .shown([]))
        #expect(model.selection == nil)
        #expect(model.detail == nil)
    }

    @Test func `the add button presents the link sheet for a new bike`() {
        let model = model(Fakes())

        model.showLink()

        #expect(model.sheet == .linkNewBike)
        #expect(model.makeLinkModel().target == .newBike)
    }
}
