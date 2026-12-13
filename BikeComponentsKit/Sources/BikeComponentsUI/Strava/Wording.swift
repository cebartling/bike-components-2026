import BikeComponentsCore
import Foundation
import SwiftUI

/// How errors read (ADR-0011, ADR-0018): one wording function per Core error enum, returning a
/// catalog symbol. A case's detail is English debugging text, shown under it verbatim. A case
/// that carries a time takes the view's locale, calendar and time zone.
enum Wording {
    struct DateContext {
        let locale: Locale
        let calendar: Calendar
        let timeZone: TimeZone

        func time(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(
                date: .omitted,
                time: .shortened,
                locale: locale,
                calendar: calendar,
                timeZone: timeZone,
            ))
        }
    }

    /// An alert's message is one `Text`, so a detail follows the words on its own line.
    static func alertMessage(_ words: LocalizedStringResource, detail: String?, locale: Locale) -> Text {
        guard let detail else { return Text(words) }
        var words = words
        words.locale = locale
        return Text(verbatim: String(localized: words) + "\n\n" + detail)
    }

    static func source(_ error: SourceError, _ dates: DateContext) -> LocalizedStringResource {
        switch error {
        case .notConnected: .sourceNotConnected
        case .authorizationRejected: .sourceAuthorizationRejected
        case let .rateLimited(resetsAt): .sourceRateLimited(dates.time(resetsAt))
        case .offline: .sourceOffline
        case .unavailable: .sourceUnavailable
        case .unreadableResponse: .sourceUnreadableResponse
        case .cancelled: .operationCancelled
        case .invalidCallback: .sourceInvalidCallback
        case .missingScopes: .sourceMissingScopes
        }
    }

    static func detail(_ error: SourceError) -> String? {
        switch error {
        case let .unavailable(detail), let .unreadableResponse(detail): detail
        case .notConnected, .authorizationRejected, .rateLimited, .offline, .cancelled, .invalidCallback,
             .missingScopes: nil
        }
    }

    static func repository(_ error: RepositoryError) -> LocalizedStringResource {
        switch error {
        case .gearIDTaken: .repositoryGearIDTaken
        case .unreadableRecord: .repositoryUnreadableRecord
        case .storeFailed: .repositoryStoreFailed
        }
    }

    static func detail(_ error: RepositoryError) -> String? {
        switch error {
        case let .unreadableRecord(detail), let .storeFailed(detail): detail
        case .gearIDTaken: nil
        }
    }

    static func sync(_ error: SyncError, _ dates: DateContext) -> LocalizedStringResource {
        switch error {
        case let .source(error): source(error, dates)
        case let .repository(error): repository(error)
        case .cancelled: .operationCancelled
        }
    }

    static func detail(_ error: SyncError) -> String? {
        switch error {
        case let .source(error): detail(error)
        case let .repository(error): detail(error)
        case .cancelled: nil
        }
    }

    static func disconnect(_ error: DisconnectError, _ dates: DateContext) -> LocalizedStringResource {
        switch error {
        case let .source(error): source(error, dates)
        case let .repository(error), let .unlink(error): repository(error)
        }
    }

    static func detail(_ error: DisconnectError) -> String? {
        switch error {
        case let .source(error): detail(error)
        case let .repository(error), let .unlink(error): detail(error)
        }
    }

    static func connect(_ failure: ConnectStravaModel.Failure, _ dates: DateContext) -> LocalizedStringResource {
        switch failure {
        case let .source(error): source(error, dates)
        case .signInFailed: .connectSignInFailed
        case .disconnecting: .connectDisconnecting
        }
    }

    static func detail(_ failure: ConnectStravaModel.Failure) -> String? {
        switch failure {
        case let .source(error): detail(error)
        case let .signInFailed(detail): detail
        case .disconnecting: nil
        }
    }

    static func link(_ failure: LinkBikeModel.Failure) -> LocalizedStringResource {
        switch failure {
        case .notOffered: .linkBikeNotOffered
        case .alreadyLinked: .linkBikeAlreadyLinked
        case .disconnecting: .linkBikeDisconnecting
        case let .repository(error): repository(error)
        }
    }

    static func detail(_ failure: LinkBikeModel.Failure) -> String? {
        switch failure {
        case let .repository(error): detail(error)
        case .notOffered, .alreadyLinked, .disconnecting: nil
        }
    }

    static func componentRule(_ error: ComponentRuleError) -> LocalizedStringResource {
        switch error {
        case .afterNow: .componentRuleAfterNow
        case .endNotAfterStart: .componentRuleEndNotAfterStart
        case .overlaps: .componentRuleOverlaps
        case .retired: .componentRuleRetired
        case .afterRetirement: .componentRuleAfterRetirement
        case .notInstalled: .componentRuleNotInstalled
        case .alreadyInstalled: .componentRuleAlreadyInstalled
        case .installationGone: .componentRuleInstallationGone
        case .serviceRecordGone: .componentRuleServiceRecordGone
        }
    }

    static func addComponent(_ failure: AddComponentModel.Failure) -> LocalizedStringResource {
        switch failure {
        case .bikeGone: .addComponentBikeGone
        case let .refused(error): componentRule(error)
        case let .repository(error): repository(error)
        }
    }

    static func detail(_ failure: AddComponentModel.Failure) -> String? {
        switch failure {
        case let .repository(error): detail(error)
        case .bikeGone, .refused: nil
        }
    }
}

/// The connection status's words, symbol and color (ADR-0019): the color goes on the symbol only.
extension ConnectionStatus {
    var words: LocalizedStringResource {
        switch self {
        case .notConnected: .stravaStatusNotConnected
        case .connected: .stravaStatusConnected
        case .needsReconnect: .stravaStatusNeedsReconnect
        }
    }

    var symbol: String {
        switch self {
        case .notConnected: "circle.dashed"
        case .connected: "checkmark.circle.fill"
        case .needsReconnect: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .notConnected: .secondary
        case .connected: .green
        case .needsReconnect: .orange
        }
    }
}

/// Why a bike shows none of Strava's details (ADR-0026, ADR-0030).
extension MissingStravaDetails {
    var words: LocalizedStringResource {
        switch self {
        case .unlinked: .bikeUnlinked
        case .notSynced: .bikeNotSynced
        case .notInBikeList: .bikeNotInStravaBikeList
        }
    }
}
