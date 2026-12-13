import BikeComponentsCore
import SwiftUI

/// The bike screen (ADR-0026, ADR-0029, ADR-0031, ADR-0034): the name shown, Strava's cached
/// details or why there are none, the components on the bike with their service status and the
/// sheet adding one, renaming and deleting.
struct BikeView: View {
    @Bindable var model: BikeModel
    @State private var renaming = false
    @State private var draftName = ""
    @State private var confirmingDelete = false
    @Environment(\.locale) private var locale

    var body: some View {
        content
            .navigationTitle(title)
            .task(id: model.syncModel.savedChanges) { await model.load() }
            .toolbar {
                if case let .shown(shown) = model.content {
                    Button(.bikeRenameButton) {
                        draftName = shown.ownName ?? ""
                        renaming = true
                    }
                }
            }
            .alert(Text(.bikeRenameTitle), isPresented: $renaming) {
                TextField(text: $draftName, prompt: stravaNamePrompt) {
                    Text(.bikeNameField)
                }
                Button(.bikeRenameSaveButton) {
                    Task { await model.rename(to: draftName) }
                }
                Button(.cancelButton, role: .cancel) {}
            } message: {
                Text(.bikeRenameMessage)
            }
            .confirmationDialog(
                Text(.bikeDeleteConfirmTitle),
                isPresented: $confirmingDelete,
                titleVisibility: .visible,
            ) {
                Button(.bikeDeleteButton, role: .destructive) {
                    Task { await model.delete() }
                }
            } message: {
                Text(.bikeDeleteConfirmMessage)
            }
            .sheet(item: $model.sheet, onDismiss: { Task { await model.load() } }, content: { sheet in
                switch sheet {
                case .link: LinkBikeView(makeModel: model.makeLinkModel)
                case .addComponent: AddComponentView(makeModel: model.makeAddModel)
                }
            })
            .alert(failureTitle, isPresented: failureShown) {
                Button(.okButton, role: .cancel) {}
            } message: {
                failureMessage
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.content {
        case .loading:
            ProgressView()
        case let .shown(shown):
            List {
                stravaSection(shown.details.strava)
                componentsSection(shown.components)
                Section {
                    Button(.bikeDeleteButton, role: .destructive) { confirmingDelete = true }
                }
            }
        case .gone:
            ContentUnavailableView(.bikeGoneTitle, systemImage: "bicycle")
        case let .failed(error):
            ContentUnavailableView {
                Label(.bikeLoadFailedTitle, systemImage: "exclamationmark.triangle")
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

    private var title: Text {
        guard case let .shown(shown) = model.content else { return Text(verbatim: "") }
        switch shown.details.name {
        case let .named(name): return Text(verbatim: name)
        case .unnamed: return Text(.bikeUnnamed)
        }
    }

    // MARK: Strava

    private func stravaSection(_ strava: StravaDetails) -> some View {
        Section {
            switch strava {
            case let .cached(bike):
                LabeledContent {
                    Text(verbatim: bike.name)
                } label: {
                    Text(.bikeStravaName)
                }
                LabeledContent {
                    Text(verbatim: DistanceFormat.text(bike.distance, locale: locale, fractionDigits: 0))
                        .monospacedDigit()
                } label: {
                    Text(.bikeOdometer)
                }
                if let brand = bike.brand {
                    LabeledContent {
                        Text(verbatim: brand)
                    } label: {
                        Text(.bikeBrand)
                    }
                }
                if let model = bike.model {
                    LabeledContent {
                        Text(verbatim: model)
                    } label: {
                        Text(.bikeModel)
                    }
                }
            case let .missing(why):
                Text(why.words).foregroundStyle(.secondary)
                if model.canLink {
                    Button(.bikeLinkButton) { model.showLink() }
                }
            }
        } header: {
            Text(.bikeStravaSection)
        }
    }

    // MARK: Components

    private func componentsSection(_ components: [BikeModel.ComponentOnBike]) -> some View {
        Section {
            if components.isEmpty {
                Text(.bikeNoComponents).foregroundStyle(.secondary)
            }
            ForEach(components, id: \.component.id) { component in
                componentRow(component)
            }
            Button(.bikeAddComponentButton, systemImage: "plus") { model.showAddComponent() }
        } header: {
            Text(.bikeComponentsSection)
        }
    }

    /// The kind, the name the user typed under it, and the status, its color on the symbol only.
    private func componentRow(_ shown: BikeModel.ComponentOnBike) -> some View {
        LabeledContent {
            if let status = shown.status {
                Label {
                    Text(status.words)
                } icon: {
                    Image(systemName: status.symbol).foregroundStyle(status.color)
                }
            }
        } label: {
            Text(shown.component.kind.words)
            if let name = shown.component.name {
                Text(verbatim: name)
            }
        }
    }

    /// Strava's cached name as the rename field's prompt (ADR-0026), never its text.
    private var stravaNamePrompt: Text? {
        guard case let .shown(shown) = model.content, case let .cached(bike) = shown.details.strava else {
            return nil
        }
        return Text(verbatim: bike.name)
    }

    // MARK: Failure alert

    private var failureShown: Binding<Bool> {
        Binding(
            get: { model.failure != nil },
            set: { shown in
                if !shown {
                    model.dismissFailure()
                }
            },
        )
    }

    private var failureTitle: Text {
        switch model.failure {
        case .rename, nil: Text(.bikeRenameFailedTitle)
        case .delete: Text(.bikeDeleteFailedTitle)
        }
    }

    private var failureMessage: Text {
        switch model.failure {
        case let .rename(error), let .delete(error):
            Wording.alertMessage(Wording.repository(error), detail: Wording.detail(error), locale: locale)
        case nil:
            Text(verbatim: "")
        }
    }
}
