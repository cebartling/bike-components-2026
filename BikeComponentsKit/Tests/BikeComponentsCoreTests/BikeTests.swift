import BikeComponentsCore
import Foundation
import Testing

private let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

struct Bikes {
    @Test func `an empty gear ID is no gear ID, so the bike is unlinked`() {
        #expect(Bike(id: id, gearID: "").gearID == nil)
    }

    @Test func `a gear ID is kept as given`() {
        #expect(Bike(id: id, gearID: "b1000").gearID == "b1000")
    }
}
