import BikeComponentsCore
import SwiftUI

/// The component screen (ADR-0034), pushed from the bike screen's or Spares & retired's list: the
/// fields and where the component is, its service status with each measure's progress, its wear
/// or why it isn't known, and its installations and service history, newest first.
struct ComponentView: View {
    @State private var model: ComponentModel
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    init(makeModel: () -> ComponentModel) {
        _model = State(initialValue: makeModel())
    }

    var body: some View {
        content
            .navigationTitle(title)
            .task(id: model.syncModel.savedChanges) { await model.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.content {
        case .loading:
            ProgressView()
        case let .shown(shown):
            List {
                detailsSection(shown)
                if let notes = shown.component.notes {
                    Section {
                        Text(verbatim: notes)
                    } header: {
                        Text(.componentNotesSection)
                    }
                }
                if let status = shown.wear.status {
                    serviceSection(status: status, measures: shown.wear.measures)
                }
                wearSection(shown)
                installationsSection(shown.installations)
                serviceRecordsSection(shown.serviceRecords)
            }
        case .gone:
            ContentUnavailableView(.componentGoneTitle, systemImage: "shippingbox")
        case let .failed(error):
            ContentUnavailableView {
                Label(.componentLoadFailedTitle, systemImage: "exclamationmark.triangle")
            } description: {
                Text(Wording.repository(error))
                if let detail = Wording.detail(error) {
                    Text(verbatim: detail)
                }
            } actions: {
                Button(.retryButton) { Task { await model.load() } }
            }
        }
    }

    /// The name the user typed, else the kind.
    private var title: Text {
        guard case let .shown(shown) = model.content else { return Text(verbatim: "") }
        if let name = shown.component.name {
            return Text(verbatim: name)
        }
        return Text(shown.component.kind.words)
    }

    // MARK: Details

    private func detailsSection(_ shown: ComponentModel.Shown) -> some View {
        let component = shown.component
        return Section {
            LabeledContent {
                Text(component.kind.words)
            } label: {
                Text(.componentKindLabel)
            }
            if let name = component.name {
                row(.componentNameLabel, name)
            }
            if let brand = component.brand {
                row(.componentBrandLabel, brand)
            }
            if let model = component.model {
                row(.componentModelLabel, model)
            }
            placeRow(shown.place)
            if let purchased = component.purchased {
                LabeledContent {
                    Text(purchased, format: dateStyle)
                } label: {
                    Text(.componentPurchasedLabel)
                }
            }
        } header: {
            Text(.componentDetailsSection)
        }
    }

    /// Text the user typed, under its label.
    private func row(_ label: LocalizedStringResource, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value)
        } label: {
            Text(label)
        }
    }

    @ViewBuilder
    private func placeRow(_ place: ComponentModel.Place) -> some View {
        switch place {
        case let .bike(name):
            LabeledContent {
                bikeName(name)
            } label: {
                Text(.componentBikeLabel)
            }
        case .spare:
            Text(.componentSpare)
        case let .retired(date):
            LabeledContent {
                Text(date, format: dateStyle)
            } label: {
                Text(.componentRetiredLabel)
            }
        }
    }

    /// A bike's name shown (ADR-0026). Why an unnamed bike has no name is on its own screen.
    private func bikeName(_ name: BikeName?) -> Text {
        switch name {
        case let .named(name): Text(verbatim: name)
        case .unnamed: Text(.bikeUnnamed)
        case nil: Text(.componentBikeDeleted)
        }
    }

    // MARK: Service

    private func serviceSection(status: ServiceStatus, measures: [MeasureProgress]) -> some View {
        Section {
            LabeledContent {
                ServiceStatusLabel(status: status)
            } label: {
                Text(.componentStatusLabel)
            }
            // The interval's measures, in Core's fixed order.
            ForEach(measures.indices, id: \.self) { index in
                measureRow(measures[index])
            }
        } header: {
            Text(.componentServiceSection)
        }
    }

    private func measureRow(_ progress: MeasureProgress) -> some View {
        VStack(alignment: .leading) {
            LabeledContent {
                measureValue(progress).monospacedDigit()
            } label: {
                measureLabel(progress.measure)
            }
            if let share = progress.share {
                // Past 100% the bar stays full: the status says overdue.
                ProgressView(value: min(max(share, 0), 1))
                    .tint(progress.status.color)
            }
        }
    }

    private func measureLabel(_ measure: MeasureProgress.Measure) -> Text {
        switch measure {
        case let .distance(distance, _):
            Text(.componentMeasureEvery(DistanceFormat.text(distance, locale: locale, fractionDigits: 0)))
        case let .rideTime(rideTime, _):
            Text(.componentMeasureEvery(duration(rideTime)))
        case let .months(months, _):
            Text(.componentMeasureEveryMonths(months))
        }
    }

    private func measureValue(_ progress: MeasureProgress) -> Text {
        switch (progress.measure, progress.status) {
        case let (_, .unknown(why)):
            Text(why.words)
        case let (.distance(_, ridden?), _):
            Text(verbatim: DistanceFormat.text(ridden, locale: locale, fractionDigits: 0))
        case let (.rideTime(_, ridden?), _):
            Text(verbatim: duration(ridden))
        case let (.months(_, ends?), _):
            Text(.componentMeasureEnds(ends.formatted(dateStyle)))
        case (.months(_, nil), _):
            Text(.componentMeasureNotStarted)
        case (.distance(_, nil), _), (.rideTime(_, nil), _):
            // Core leaves a distance or ride time without a value only while the wear is
            // unknown, which the first case shows.
            Text(verbatim: "")
        }
    }

    // MARK: Wear

    private func wearSection(_ shown: ComponentModel.Shown) -> some View {
        Section {
            wearRow(.componentWearLifetime, shown.wear.lifetime)
            if shown.component.interval != nil {
                wearRow(.componentWearThisInterval, shown.wear.sinceIntervalStart)
            }
        } header: {
            Text(.componentWearSection)
        }
    }

    private func wearRow(_ label: LocalizedStringResource, _ total: WearTotal) -> some View {
        LabeledContent {
            switch total {
            case let .known(wear):
                VStack(alignment: .trailing) {
                    Text(verbatim: DistanceFormat.text(wear.distance, locale: locale, fractionDigits: 0))
                    Text(verbatim: duration(wear.movingTime))
                }
                .monospacedDigit()
            case let .unknown(why):
                Text(why.words)
            }
        } label: {
            Text(label)
        }
    }

    // MARK: History

    private func installationsSection(_ installations: [ComponentModel.InstallationOnBike]) -> some View {
        Section {
            if installations.isEmpty {
                Text(.componentNoInstallations).foregroundStyle(.secondary)
            }
            ForEach(installations, id: \.installation.id) { shown in
                LabeledContent {
                    installationDates(shown.installation)
                } label: {
                    bikeName(shown.bike)
                }
            }
        } header: {
            Text(.componentInstallationsSection)
        }
    }

    private func installationDates(_ installation: Installation) -> Text {
        guard let end = installation.end else {
            return Text(.componentInstalledSince(installation.start.formatted(dateStyle)))
        }
        // Core reads an end no earlier than its start; `max` keeps a merged record that breaks
        // the rule from trapping the range.
        return Text(installation.start ..< max(installation.start, end), format: intervalStyle)
    }

    private func serviceRecordsSection(_ records: [ServiceRecord]) -> some View {
        Section {
            if records.isEmpty {
                Text(.componentNoServiceRecords).foregroundStyle(.secondary)
            }
            ForEach(records, id: \.id) { record in
                VStack(alignment: .leading) {
                    Text(record.date, format: dateStyle)
                    if let notes = record.notes {
                        Text(verbatim: notes).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text(.componentServiceRecordsSection)
        }
    }
}

// MARK: Formats

private extension ComponentView {
    /// Dates in the environment's locale, calendar and time zone (ADR-0018).
    var dateStyle: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
    }

    var intervalStyle: Date.IntervalFormatStyle {
        Date.IntervalFormatStyle(
            date: .abbreviated,
            time: .omitted,
            locale: locale,
            calendar: calendar,
            timeZone: timeZone,
        )
    }

    /// A ride time in hours and minutes (ADR-0018).
    func duration(_ duration: Duration) -> String {
        duration.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
    }
}
