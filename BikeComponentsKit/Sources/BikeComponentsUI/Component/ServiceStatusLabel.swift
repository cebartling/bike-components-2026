import BikeComponentsCore
import SwiftUI

/// A service status's words beside its symbol, with its color on the symbol only (ADR-0019).
struct ServiceStatusLabel: View {
    let status: ServiceStatus

    var body: some View {
        Label {
            Text(status.words)
        } icon: {
            Image(systemName: status.symbol).foregroundStyle(status.color)
        }
    }
}
