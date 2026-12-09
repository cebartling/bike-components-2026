import BikeComponentsCore
import Foundation
import Testing

private let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

private func component(text: String) -> Component {
    Component(
        id: id,
        kind: .chain,
        name: text,
        brand: text,
        model: text,
        notes: text,
        purchased: nil,
        retired: nil,
        interval: nil,
    )
}

struct Components {
    @Test(arguments: [
        ("Race chain", "Race chain"),
        ("  Race chain\n", "Race chain"),
        ("KMC  X11", "KMC  X11"),
    ])
    func `text fields are trimmed at their ends only`(typed: String, kept: String) {
        let component = component(text: typed)

        #expect([component.name, component.brand, component.model, component.notes] == [kept, kept, kept, kept])
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func `an empty text field is no value`(typed: String) {
        let component = component(text: typed)

        #expect([component.name, component.brand, component.model, component.notes] == [nil, nil, nil, nil])
    }
}

struct `Component kinds` {
    @Test func `the kinds are a fixed list, stored by these raw values`() {
        #expect(ComponentKind.allCases.map(\.rawValue) == [
            "chain", "cassette", "chainring", "derailleur", "bottomBracket", "tyre", "wheel", "brakePads",
            "rotor", "fork", "shock", "dropperPost", "headset", "pedals", "other",
        ])
    }

    @Test func `the drivetrain kinds are the chain, cassette, chainring, derailleur, bottom bracket and pedals`() {
        #expect(ComponentKind.allCases.filter(\.isDrivetrain) == [
            .chain, .cassette, .chainring, .derailleur, .bottomBracket, .pedals,
        ])
    }
}
