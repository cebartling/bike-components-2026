import BikeComponentsCore
import SwiftUI

/// The root screen (ADR-0014): the bikes and the Strava entry in the sidebar, the selected
/// entry's screen in the detail column.
struct RootScreenView: View {
    @Bindable var model: RootModel

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            // A new selection's model gets a new view, whose `.task` loads it (ADR-0014).
            NavigationStack {
                detail
            }
            .id(model.selection)
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $model.selection) {
            Section {
                bikes
            }
            Section {
                NavigationLink(value: RootModel.Selection.strava) {
                    Label(.stravaTitle, systemImage: "arrow.triangle.2.circlepath")
                }
            }
        }
        .navigationTitle(.bikesTitle)
        .task(id: model.syncModel.savedChanges) { await model.load() }
    }

    @ViewBuilder
    private var bikes: some View {
        switch model.bikes {
        case .loading:
            ProgressView()
        case let .shown(bikes) where bikes.isEmpty:
            ContentUnavailableView(.bikesEmptyTitle, systemImage: "bicycle")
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
        case let .bike(id):
            // Until the bike screen (#4, step 4.5).
            if let name = model.name(of: id) {
                ContentUnavailableView {
                    Label {
                        BikeNameView(name: name)
                    } icon: {
                        Image(systemName: "bicycle")
                    }
                }
            }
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
