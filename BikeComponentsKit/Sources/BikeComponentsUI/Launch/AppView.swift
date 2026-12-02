import SwiftUI

/// The app once it has launched: the first screen, and the sync when the app becomes active
/// (ADR-0025). It owns the screen's model, built once from `AppModels`' factory (ADR-0010).
struct AppView: View {
    let models: AppModels
    @State private var stravaModel: StravaModel
    @Environment(\.scenePhase) private var scenePhase

    init(models: AppModels) {
        self.models = models
        _stravaModel = State(initialValue: models.makeStravaModel())
    }

    var body: some View {
        NavigationStack {
            StravaView(model: stravaModel)
        }
        // At launch (`initial`) and whenever the app becomes active, purge and sync if one is
        // due; leaving the foreground cancels a rate-limit wait (ADR-0025).
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                Task { await models.syncModel.appBecameActive() }
            case .background:
                models.syncModel.appLeftForeground()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }
}
