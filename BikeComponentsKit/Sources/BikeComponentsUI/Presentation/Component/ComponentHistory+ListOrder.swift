import BikeComponentsCore
import Foundation

extension ComponentHistory {
    /// How screens list components: in the kinds' order, then by name, case-insensitive and
    /// numeric, unnamed last. Ties by `UUID`.
    static func listOrder(_ left: ComponentHistory, _ right: ComponentHistory) -> Bool {
        if left.component.kind != right.component.kind {
            return kindOrder(left.component.kind) < kindOrder(right.component.kind)
        }
        switch (left.component.name, right.component.name) {
        case let (left?, right?):
            let order = left.compare(right, options: [.caseInsensitive, .numeric])
            if order != .orderedSame {
                return order == .orderedAscending
            }
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        case (nil, nil):
            break
        }
        return left.component.id < right.component.id
    }

    /// The kind's place in Core's fixed list, which holds every kind.
    private static func kindOrder(_ kind: ComponentKind) -> Int {
        ComponentKind.allCases.firstIndex(of: kind) ?? ComponentKind.allCases.endIndex
    }
}
