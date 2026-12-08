import BikeComponentsCore
import SwiftUI

/// The Strava screen (ADR-0024, ADR-0025): the connection, the sync and the cached Strava bikes.
struct StravaView: View {
    /// Where the athlete removes the app's access (ADR-0025: every disconnect links it).
    private static let stravaSettings = URL(string: "https://www.strava.com/settings/apps")!
    /// The user's Strava account (ADR-0033): their profile settings, since the app keeps no athlete ID.
    private static let stravaAccount = URL(string: "https://www.strava.com/settings/profile")!

    @Bindable var model: StravaModel
    @State private var confirmingDisconnect = false
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        List {
            connectionSection
            syncSection
            bikesSection
            privacySupportSection
        }
        .navigationTitle(.stravaTitle)
        // Strava's brand guidelines: the Strava name no larger than the text around it.
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.syncModel.savedChanges) { await model.load() }
        .sheet(item: $model.sheet, onDismiss: { Task { await model.load() } }, content: { sheet in
            switch sheet {
            case .connect: ConnectStravaView(makeModel: model.makeConnectModel)
            }
        })
        .confirmationDialog(
            Text(.stravaDisconnectConfirmTitle),
            isPresented: $confirmingDisconnect,
            titleVisibility: .visible,
        ) {
            Button(.stravaDisconnectConfirmButton, role: .destructive) {
                Task { await model.disconnect() }
            }
        } message: {
            Text(.stravaDisconnectConfirmMessage)
        }
        .alert(disconnectAlertTitle, isPresented: disconnectAlertShown) {
            Button(.stravaOpenSettingsButton) { openURL(Self.stravaSettings) }
            Button(.okButton, role: .cancel) {}
        } message: {
            disconnectAlertMessage
        }
    }

    private var dates: Wording.DateContext {
        Wording.DateContext(locale: locale, calendar: calendar, timeZone: timeZone)
    }

    // MARK: Connection

    private var connectionSection: some View {
        Section {
            if let status = model.status {
                Label {
                    Text(status.words)
                } icon: {
                    Image(systemName: status.symbol).foregroundStyle(status.color)
                }
                if status == .needsReconnect {
                    Text(.stravaNeedsReconnectExplanation).foregroundStyle(.secondary)
                }
                if status == .needsReconnect {
                    Button(.stravaReconnectButton) { model.showConnect() }
                } else if status == .notConnected {
                    Button(.stravaConnectButton) { model.showConnect() }
                }
                if status != .notConnected {
                    Link(destination: Self.stravaAccount) { Text(.stravaAccountLink) }
                    Button(.stravaDisconnectButton, role: .destructive) { confirmingDisconnect = true }
                }
            } else {
                ProgressView()
            }
        } header: {
            Text(.stravaConnectionSection)
        }
    }

    // MARK: Sync

    private var syncSection: some View {
        Section {
            // ADR-0019: side by side at standard sizes, stacked at accessibility sizes.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading) {
                    Text(.stravaLastSynced)
                    lastSynced.foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                LabeledContent {
                    lastSynced
                } label: {
                    Text(.stravaLastSynced)
                }
            }
            activityRow
            if let failure = model.syncModel.failure {
                VStack(alignment: .leading) {
                    Text(.stravaSyncFailed)
                    Text(Wording.sync(failure, dates)).foregroundStyle(.secondary)
                    if let detail = Wording.detail(failure) {
                        Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Button(.stravaSyncNowButton) {
                Task { await model.syncNow() }
            }
            .disabled(model.status != .connected || isSyncing)
        } header: {
            Text(.stravaSyncSection)
        }
    }

    private var lastSynced: Text {
        if let lastCompletedSync = model.syncModel.lastCompletedSync {
            Text(lastCompletedSync, format: .dateTime)
        } else {
            Text(.stravaNeverSynced)
        }
    }

    @ViewBuilder
    private var activityRow: some View {
        switch model.syncModel.activity {
        case .idle:
            EmptyView()
        case let .syncing(ridesSaved):
            Label {
                Text(.stravaSyncingRides(ridesSaved))
            } icon: {
                ProgressView()
            }
        case let .waiting(until):
            Text(.stravaWaitingUntil(dates.time(until)))
        case let .paused(error, _):
            VStack(alignment: .leading) {
                Text(.stravaPaused)
                Text(Wording.source(error, dates)).foregroundStyle(.secondary)
            }
        }
    }

    private var isSyncing: Bool {
        if case .syncing = model.syncModel.activity {
            return true
        }
        return false
    }

    // MARK: Bikes

    private var bikesSection: some View {
        Section {
            switch model.bikes {
            case .loading:
                ProgressView()
            case .syncNeeded:
                ContentUnavailableView {
                    Label(.stravaBikesSyncNeededTitle, systemImage: "arrow.triangle.2.circlepath")
                } description: {
                    Text(.stravaBikesSyncNeededMessage)
                }
            case let .shown(bikes) where bikes.isEmpty:
                ContentUnavailableView(.stravaBikesEmptyTitle, systemImage: "bicycle")
            case let .shown(bikes):
                ForEach(bikes, id: \.gearID) { bike in
                    StravaBikeRow(bike: bike)
                }
            case let .failed(error):
                ContentUnavailableView {
                    Label(.stravaBikesLoadFailedTitle, systemImage: "exclamationmark.triangle")
                } description: {
                    Text(Wording.repository(error))
                    if let detail = Wording.detail(error) {
                        Text(verbatim: detail)
                    }
                } actions: {
                    Button(.retryButton) { Task { await model.load() } }
                }
            }
        } header: {
            Text(.stravaBikesSection)
        }
    }

    // MARK: Privacy and support

    /// Always shown, so both stay reachable after the connect sheet (ADR-0033).
    private var privacySupportSection: some View {
        Section {
            Link(destination: PolicyLinks.privacyPolicy) { Text(.privacyPolicyLink) }
            Link(destination: PolicyLinks.support) { Text(.supportLink) }
        } header: {
            Text(.stravaPrivacySupportSection)
        }
    }

    // MARK: Disconnect alert

    private var disconnectAlertShown: Binding<Bool> {
        Binding(
            get: { model.disconnectResult != nil },
            set: { shown in
                if !shown {
                    model.dismissDisconnectResult()
                }
            },
        )
    }

    private var disconnectAlertTitle: Text {
        switch model.disconnectResult {
        case .failure: Text(.stravaDisconnectFailedTitle)
        case .success, nil: Text(.stravaDisconnectedTitle)
        }
    }

    private var disconnectAlertMessage: Text {
        switch model.disconnectResult {
        case .success(.revoked), nil:
            Text(.stravaDisconnectedMessage)
        case .success(.revokeFailed):
            Text(.stravaDisconnectedRevokeFailedMessage)
        case let .failure(error):
            Wording.alertMessage(Wording.disconnect(error, dates), detail: Wording.detail(error), locale: locale)
        }
    }
}

/// One cached Strava bike: its name, make and distance, read as one element.
private struct StravaBikeRow: View {
    let bike: StravaBike
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: bike.name).font(.headline)
                if bike.isPrimary {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.tint)
                        .accessibilityLabel(Text(.stravaPrimaryBike))
                }
            }
            if let make {
                Text(verbatim: make).foregroundStyle(.secondary)
            }
            Text(verbatim: DistanceFormat.text(bike.distance, locale: locale, fractionDigits: 0))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private var make: String? {
        let parts = [bike.brand, bike.model].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
