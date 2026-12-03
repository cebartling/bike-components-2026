import AuthenticationServices
import BikeComponentsCore
import SwiftUI

/// The connect sheet (ADR-0024, ADR-0025): the consent text, then Strava's sign-in in the web
/// authentication session, whose result goes to the model.
///
/// The consent text keeps a draft line where ADR-0024's privacy policy and support contact
/// links would go: ADR-0027 dropped them while the author is the only user (bead az2.7 weighs
/// that against Strava's API Policy).
struct ConnectStravaView: View {
    @State private var model: ConnectStravaModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    init(makeModel: () -> ConnectStravaModel) {
        _model = State(initialValue: makeModel())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(.connectConsentReads)
                    Text(.connectConsentHow)
                    Text(.connectConsentWithdraw)
                } footer: {
                    Text(.connectConsentDraftNotice)
                }
                Section {
                    // Strava's own "Connect with Strava" button, unmodified (ADR-0028): its
                    // guidelines want it 48 points tall, and it links to Strava's authorize page
                    // through the broker's redirect.
                    Button {
                        Task { await connect() }
                    } label: {
                        Image(.connectWithStrava)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 48)
                            .accessibilityLabel(Text(.connectWithStravaButton))
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .disabled(model.isConnecting)
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle(.connectTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.cancelButton) { dismiss() }
                }
            }
            .alert(Text(.connectFailedTitle), isPresented: failureShown) {
                Button(.okButton, role: .cancel) {}
            } message: {
                failureMessage
            }
        }
    }

    /// Runs the sign-in and hands every way it can end to the model, exactly once (ADR-0025).
    private func connect() async {
        let request = await model.authorizationRequest()
        let result: ConnectResult
        do {
            let callback = try await webAuthenticationSession.authenticate(
                using: request.url,
                callback: .https(host: request.callbackHost, path: request.callbackPath),
                preferredBrowserSession: .ephemeral,
                additionalHeaderFields: [:],
            )
            result = .callback(callback)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            result = .cancelled
        } catch {
            // ADR-0011: the error's type and code only, never its description, which can hold the URL.
            let nsError = error as NSError
            result = .failed(detail: "\(type(of: error)) \(nsError.domain) \(nsError.code)")
        }
        if await model.connect(result, request: request) {
            dismiss()
        }
    }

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
        let dates = Wording.DateContext(locale: locale, calendar: calendar, timeZone: timeZone)
        var words = Wording.connect(failure, dates)
        guard let detail = Wording.detail(failure) else { return Text(words) }
        words.locale = locale
        return Text(verbatim: String(localized: words) + "\n\n" + detail)
    }
}
