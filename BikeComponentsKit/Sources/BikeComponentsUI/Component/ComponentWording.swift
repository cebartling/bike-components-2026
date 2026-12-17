import BikeComponentsCore
import SwiftUI

/// A component kind's words (ADR-0019, ADR-0034).
extension ComponentKind {
    var words: LocalizedStringResource {
        switch self {
        case .chain: .componentKindChain
        case .cassette: .componentKindCassette
        case .chainring: .componentKindChainring
        case .derailleur: .componentKindDerailleur
        case .bottomBracket: .componentKindBottomBracket
        case .tyre: .componentKindTyre
        case .wheel: .componentKindWheel
        case .brakePads: .componentKindBrakePads
        case .rotor: .componentKindRotor
        case .fork: .componentKindFork
        case .shock: .componentKindShock
        case .dropperPost: .componentKindDropperPost
        case .headset: .componentKindHeadset
        case .pedals: .componentKindPedals
        case .other: .componentKindOther
        }
    }
}

/// Why a component's wear isn't known (ADR-0034).
extension MissingWear {
    var words: LocalizedStringResource {
        switch self {
        case .unlinked: .missingWearUnlinked
        case .notSynced: .missingWearNotSynced
        }
    }
}

/// A service status's words, symbol and color (ADR-0019, ADR-0034): the color goes on the symbol
/// only. An unknown status's reason is the bike's link or sync state, which the bike screen shows.
extension ServiceStatus {
    var words: LocalizedStringResource {
        switch self {
        case .fine: .serviceStatusFine
        case .due: .serviceStatusDue
        case .overdue: .serviceStatusOverdue
        case .unknown: .serviceStatusUnknown
        }
    }

    var symbol: String {
        switch self {
        case .fine: "checkmark.circle.fill"
        case .due: "exclamationmark.circle.fill"
        case .overdue: "exclamationmark.triangle.fill"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .fine: .green
        case .due: .orange
        case .overdue: .red
        case .unknown: .secondary
        }
    }
}
