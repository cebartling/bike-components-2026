import SwiftUI

/// The app once it has launched: the root screen, and the sync when the app becomes active
/// (ADR-0025). It owns the root screen's model, built once from `AppModels`' factory (ADR-0010,
/// ADR-0014).
struct AppView: View {
    let models: AppModels
    @State private var rootModel: RootModel
    @Environment(\.scenePhase) private var scenePhase

    init(models: AppModels) {
        self.models = models
        _rootModel = State(initialValue: models.makeRootModel())
    }

    var body: some View {
        RootScreenView(model: rootModel)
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
