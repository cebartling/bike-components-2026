import BikeComponentsCore
import SwiftUI

/// The add-component sheet (ADR-0034): the kind, fields and service interval of a component
/// installed on the bike at a time defaulting to now, or added as a spare. The interval's
/// distance is a whole number in km or mi by `DistanceFormat`'s rule, stored in that unit; ride
/// time is in whole hours and calendar time in whole months. The fields bind text, which the
/// model parses (ADR-0035).
struct AddComponentView: View {
    @State private var model: AddComponentModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    init(makeModel: () -> AddComponentModel) {
        _model = State(initialValue: makeModel())
    }

    var body: some View {
        NavigationStack {
            form
                .navigationTitle(.addComponentTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.cancelButton) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(.addComponentAddButton) {
                            Task {
                                if await model.add(distanceUnit: distanceUnit) {
                                    dismiss()
                                }
                            }
                        }
                        .disabled(!model.canAdd)
                    }
                }
                .alert(Text(.addComponentFailedTitle), isPresented: failureShown) {
                    Button(.okButton, role: .cancel) {}
                } message: {
                    failureMessage
                }
        }
    }

    private var distanceUnit: UnitLength {
        DistanceFormat.unit(for: locale)
    }

    private var form: some View {
        Form {
            Section {
                Picker(selection: $model.kind) {
                    ForEach(ComponentKind.allCases, id: \.self) { kind in
                        Text(kind.words).tag(kind)
                    }
                } label: {
                    Text(.componentKindPicker)
                }
                TextField(text: $model.name) {
                    Text(.componentNameField)
                }
                TextField(text: $model.brand) {
                    Text(.componentBrandField)
                }
                TextField(text: $model.model) {
                    Text(.componentModelField)
                }
                TextField(text: $model.notes, axis: .vertical) {
                    Text(.componentNotesField)
                }
            }
            Section {
                if case .bike = model.target {
                    DatePicker(selection: $model.installed, displayedComponents: [.date, .hourAndMinute]) {
                        Text(.componentInstalledPicker)
                    }
                }
                Toggle(isOn: $model.hasPurchaseDate) {
                    Text(.componentPurchaseDateToggle)
                }
                if model.hasPurchaseDate {
                    DatePicker(selection: $model.purchased, displayedComponents: .date) {
                        Text(.componentPurchasedPicker)
                    }
                }
            }
            Section {
                wholeNumberField(.componentIntervalDistance, value: $model.intervalDistance) {
                    Text(verbatim: DistanceFormat.unitText(distanceUnit, locale: locale))
                }
                wholeNumberField(.componentIntervalRideHours, value: $model.intervalRideHours)
                wholeNumberField(.componentIntervalMonths, value: $model.intervalMonths)
            } header: {
                Text(.componentIntervalSection)
            } footer: {
                Text(.componentIntervalFooter)
            }
        }
        .disabled(model.isAdding)
    }

    /// A whole-number field, empty for no value, with `unit` after it (ADR-0034, ADR-0035).
    private func wholeNumberField(
        _ label: LocalizedStringResource,
        value: Binding<String>,
        @ViewBuilder unit: () -> some View = { EmptyView() },
    ) -> some View {
        LabeledContent {
            HStack {
                TextField(text: value) {
                    Text(label)
                }
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                unit()
            }
        } label: {
            Text(label)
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
        return Wording.alertMessage(Wording.addComponent(failure), detail: Wording.detail(failure), locale: locale)
    }
}
