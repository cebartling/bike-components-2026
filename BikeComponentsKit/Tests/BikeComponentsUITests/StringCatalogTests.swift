// ADR-0018: the generated symbols are internal to BikeComponentsUI.
@testable import BikeComponentsUI
import Foundation
import Testing

struct `String catalog` {
    /// A lookup that misses the module's catalog returns the key itself, so this
    /// fails if the symbols stop resolving through the module's catalog.
    @Test(arguments: [
        (LocalizedStringResource.stravaTitle, "Strava"),
        (.stravaSyncingRides(1), "Syncing: 1 ride saved"),
        (.stravaSyncingRides(3), "Syncing: 3 rides saved"),
        (.launchFailedTitle, "The app couldn't open its data."),
        (.stravaAccountLink, "Your Strava Account"),
        (.privacyPolicyLink, "Privacy Policy"),
        (.supportLink, "Support"),
        (.stravaPrivacySupportSection, "Privacy and Support"),
    ])
    func `generated symbols resolve to their English text`(symbol: LocalizedStringResource, english: String) {
        #expect(String(localized: symbol) == english)
    }
}
