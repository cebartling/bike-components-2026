import BikeComponentsCore
import Foundation
import Testing

private let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let componentID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
private let date = Date(timeIntervalSince1970: 1_700_000_000)

struct `Service records` {
    @Test(arguments: [
        ("New chain", "New chain"),
        ("  Cleaned and lubed\n", "Cleaned and lubed"),
    ])
    func `notes are trimmed at their ends`(typed: String, kept: String) {
        #expect(ServiceRecord(id: id, componentID: componentID, date: date, notes: typed).notes == kept)
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func `empty notes are no notes`(typed: String) {
        #expect(ServiceRecord(id: id, componentID: componentID, date: date, notes: typed).notes == nil)
    }
}
