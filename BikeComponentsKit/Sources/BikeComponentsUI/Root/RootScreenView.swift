import BikeComponentsCore
import SwiftUI

/// The root screen (ADR-0014): the bikes and the fixed entries, Spares & retired and Strava, in
/// the sidebar, the selected entry's screen in the detail column.
struct RootScreenView: View {
    @Bindable var model: RootModel

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            // A new selection's model gets a new view, whose `.task` loads it (ADR-0014).
            NavigationStack(path: $model.path) {
                detail
                    .navigationDestination(for: RootModel.Route.self) { route in
                        switch route {
                        case let .component(id): ComponentView(makeModel: { model.makeComponentModel(id) })
                        }
                    }
            }
            .id(model.selection)
        }
        // After a sync's changes and after the detail's own writes (ADR-0014). On the split view,
        // not the sidebar: in a compact width the pushed detail covers the sidebar, whose task
        // would then miss a delete until the user goes back, leaving the gone bike on screen.
        .task(id: [model.syncModel.savedChanges, model.detailSavedChanges]) { await model.load() }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $model.selection) {
            Section {
                bikes
            }
            Section {
                NavigationLink(value: RootModel.Selection.spares) {
                    Label(.sparesTitle, systemImage: "shippingbox")
                }
                NavigationLink(value: RootModel.Selection.strava) {
                    Label(.stravaTitle, systemImage: "arrow.triangle.2.circlepath")
                }
            }
        }
        .navigationTitle(.bikesTitle)
        .toolbar {
            Button(.bikesLinkButton, systemImage: "plus") { model.showLink() }
        }
        .sheet(item: $model.sheet, onDismiss: { Task { await model.load() } }, content: { sheet in
            switch sheet {
            case .linkNewBike: LinkBikeView(makeModel: model.makeLinkModel)
            }
        })
    }

    @ViewBuilder
    private var bikes: some View {
        switch model.bikes {
        case .loading:
            ProgressView()
        case let .shown(bikes) where bikes.isEmpty:
            // Linking is the only way a bike is added (ADR-0031), so the empty state points there.
            ContentUnavailableView {
                Label(.bikesEmptyTitle, systemImage: "bicycle")
            } description: {
                Text(.bikesEmptyDescription)
            }
        case let .shown(bikes):
            ForEach(bikes) { bike in
                NavigationLink(value: RootModel.Selection.bike(bike.id)) {
                    BikeNameView(name: bike.name)
                }
            }
        case let .failed(error):
            ContentUnavailableView {
                Label(.bikesLoadFailedTitle, systemImage: "exclamationmark.triangle")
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

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch model.detail {
        case let .bike(bikeModel):
            BikeView(model: bikeModel)
        case let .spares(sparesModel):
            SparesView(model: sparesModel)
        case let .strava(stravaModel):
            StravaView(model: stravaModel)
        case nil:
            ContentUnavailableView(.rootNoSelectionTitle, systemImage: "bicycle")
        }
    }
}

/// A bike's name shown (ADR-0026), or why it has none, read as one element.
private struct BikeNameView: View {
    let name: BikeName

    var body: some View {
        switch name {
        case let .named(name):
            Text(verbatim: name)
        case let .unnamed(why):
            VStack(alignment: .leading) {
                Text(.bikeUnnamed)
                Text(why.words).font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
