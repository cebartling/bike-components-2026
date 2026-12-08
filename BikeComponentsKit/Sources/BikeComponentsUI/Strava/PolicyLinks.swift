import Foundation

/// The app's privacy policy and support contact, which Strava's API Policy asks the app to link
/// (ADR-0033). Shown on the connect sheet and the Strava screen.
enum PolicyLinks {
    /// The privacy policy (§7.3), published from the app's repository.
    static let privacyPolicy =
        URL(string: "https://github.com/cebartling/bike-components-2026/blob/main/docs/privacy-policy.md")!

    /// The support contact (§2.4): the app's repository's issues.
    static let support = URL(string: "https://github.com/cebartling/bike-components-2026/issues")!
}
