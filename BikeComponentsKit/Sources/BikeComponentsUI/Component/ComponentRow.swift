import BikeComponentsCore
import SwiftUI

/// A component in a list: its kind, the name the user typed under it, and its status, if it has
/// one, with its color on the symbol only (ADR-0019).
struct ComponentRow: View {
    let component: Component
    let status: ServiceStatus?

    var body: some View {
        LabeledContent {
            if let status {
                Label {
                    Text(status.words)
                } icon: {
                    Image(systemName: status.symbol).foregroundStyle(status.color)
                }
            }
        } label: {
            Text(component.kind.words)
            if let name = component.name {
                Text(verbatim: name)
            }
        }
    }
}
