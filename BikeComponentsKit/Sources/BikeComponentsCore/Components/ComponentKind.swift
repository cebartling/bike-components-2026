import Foundation

/// What a component is, from a fixed list (ADR-0034). The store keeps the raw value, and a raw
/// value this version doesn't know makes the record unreadable (ADR-0007). Views word each kind
/// through one mapping (ADR-0019).
package enum ComponentKind: String, Sendable, CaseIterable {
    case chain
    case cassette
    case chainring
    case derailleur
    case bottomBracket
    case tyre
    case wheel
    case brakePads
    case rotor
    case fork
    case shock
    case dropperPost
    case headset
    case pedals
    case other

    /// Whether trainer rides wear it (ADR-0034).
    package var isDrivetrain: Bool {
        switch self {
        case .chain, .cassette, .chainring, .derailleur, .bottomBracket, .pedals:
            true
        case .tyre, .wheel, .brakePads, .rotor, .fork, .shock, .dropperPost, .headset, .other:
            false
        }
    }
}
