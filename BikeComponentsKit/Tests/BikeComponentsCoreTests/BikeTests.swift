import BikeComponentsCore
import Foundation
import Testing

private let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

struct Bikes {
    @Test func `an empty gear ID is no gear ID, so the bike is unlinked`() {
        #expect(Bike(id: id, gearID: "", name: nil).gearID == nil)
    }

    @Test func `a gear ID is kept as given`() {
        #expect(Bike(id: id, gearID: "b1000", name: nil).gearID == "b1000")
    }

    @Test(arguments: [
        ("Gravel Machine", "Gravel Machine"),
        ("  Gravel Machine\n", "Gravel Machine"),
        ("Old  Commuter", "Old  Commuter"),
    ])
    func `a name is trimmed at its ends only`(typed: String, kept: String) {
        #expect(Bike(id: id, gearID: nil, name: typed).name == kept)
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func `an empty name is no name`(typed: String) {
        #expect(Bike(id: id, gearID: nil, name: typed).name == nil)
    }
}
