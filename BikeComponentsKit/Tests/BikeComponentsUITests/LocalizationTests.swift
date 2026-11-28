import Foundation
import Testing

// ADR-0018: the generated symbols are internal to BikeComponentsUI.
@testable import BikeComponentsUI

struct `String catalog` {
    // A lookup that misses the module's catalog returns the key itself, so these
    // fail if the catalog isn't packaged or the symbols stop resolving through it.
    @Test(arguments: [
        (String(localized: .appName), "Bike Components"),
        (String(localized: .launchFailedTitle), "The app couldn't open its data."),
    ])
    func `generated symbols resolve to their English text`(resolved: String, english: String) {
        #expect(resolved == english)
    }
}
