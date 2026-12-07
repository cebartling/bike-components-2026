import BikeComponentsCore
import SwiftUI

/// The link sheet (ADR-0030, ADR-0026): choose a cached Strava bike and, for a new bike, an
/// optional name with Strava's name as the prompt. Cancel stays available while a link waits
/// behind a sync (ADR-0025); closing the sheet doesn't stop the link.
struct LinkBikeView: View {
    @State private var model: LinkBikeModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    init(makeModel: () -> LinkBikeModel) {
        _model = State(initialValue: makeModel())
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(.linkBikeTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.cancelButton) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(.linkBikeConfirmButton) {
                            Task {
                                if await model.link() {
                                    dismiss()
                                }
                            }
                        }
                        .disabled(!model.canLink)
                    }
                }
                .task(id: model.syncModel.savedChanges) { await model.load() }
                .alert(Text(.linkBikeFailedTitle), isPresented: failureShown) {
                    Button(.okButton, role: .cancel) {}
                } message: {
                    failureMessage
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.offer {
        case .loading:
            ProgressView()
        case let .shown(bikes):
            form(bikes)
        case .notSynced:
            ContentUnavailableView {
                Label(.linkBikeNotSyncedTitle, systemImage: "bicycle")
            } description: {
                Text(.linkBikeNotSyncedDescription)
            }
        case .allLinked:
            ContentUnavailableView {
                Label(.linkBikeAllLinkedTitle, systemImage: "link")
            } description: {
                Text(.linkBikeAllLinkedDescription)
            }
        case let .failed(error):
            ContentUnavailableView {
                Label(.linkBikeLoadFailedTitle, systemImage: "exclamationmark.triangle")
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

    private func form(_ bikes: [StravaBike]) -> some View {
        Form {
            Picker(selection: $model.selectedGearID) {
                ForEach(bikes, id: \.gearID) { bike in
                    Text(verbatim: bike.name).tag(Optional(bike.gearID))
                }
            } label: {
                Text(.linkBikeStravaBikePicker)
            }
            .pickerStyle(.inline)
            .disabled(model.isLinking)
            if model.target == .newBike {
                Section {
                    // Strava's name is the prompt, never the text (ADR-0026).
                    TextField(text: $model.name, prompt: model.selectedBike.map { Text(verbatim: $0.name) }) {
                        Text(.bikeNameField)
                    }
                    .disabled(model.isLinking)
                } footer: {
                    Text(.linkBikeNameFooter)
                }
            }
            if model.isLinking {
                Section {
                    ProgressView {
                        Text(.linkBikeLinking)
                    }
                }
            }
        }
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

    private var failureMessage: Text {
        guard let failure = model.failure else { return Text(verbatim: "") }
        return Wording.alertMessage(Wording.link(failure), detail: Wording.detail(failure), locale: locale)
    }
}
