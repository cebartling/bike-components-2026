import BikeComponentsCore
import SwiftUI

/// The Spares & retired screen (ADR-0034): the spares with their service status and the sheet
/// adding one, then the retired components.
struct SparesView: View {
    @Bindable var model: SparesModel

    var body: some View {
        content
            .navigationTitle(.sparesTitle)
            .task(id: model.syncModel.savedChanges) { await model.load() }
            .sheet(item: $model.sheet, onDismiss: { Task { await model.load() } }, content: { sheet in
                switch sheet {
                case .addSpare: AddComponentView(makeModel: model.makeAddModel)
                }
            })
    }

    @ViewBuilder
    private var content: some View {
        switch model.content {
        case .loading:
            ProgressView()
        case let .shown(shown):
            List {
                Section {
                    if shown.spares.isEmpty {
                        Text(.sparesNone).foregroundStyle(.secondary)
                    }
                    ForEach(shown.spares, id: \.component.id) { spare in
                        NavigationLink(value: RootModel.Route.component(spare.component.id)) {
                            ComponentRow(component: spare.component, status: spare.status)
                        }
                    }
                    Button(.sparesAddButton, systemImage: "plus") { model.showAddSpare() }
                } header: {
                    Text(.sparesSection)
                }
                Section {
                    if shown.retired.isEmpty {
                        Text(.sparesNoRetired).foregroundStyle(.secondary)
                    }
                    ForEach(shown.retired, id: \.id) { component in
                        NavigationLink(value: RootModel.Route.component(component.id)) {
                            ComponentRow(component: component, status: nil)
                        }
                    }
                } header: {
                    Text(.sparesRetiredSection)
                }
            }
        case let .failed(error):
            ContentUnavailableView {
                Label(.sparesLoadFailedTitle, systemImage: "exclamationmark.triangle")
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
}
