@testable import BikeComponentsUI
import Foundation
import Testing

private let distance = Measurement(value: 1_234_567, unit: UnitLength.meters)

/// ADR-0018: distances in km or mi only, chosen by the locale's measurement system.
struct `Distance format` {
    @Test(arguments: [
        ("en_US", "767 mi"),
        ("en_GB", "767 mi"),
        ("en_GB@measure=metric", "1,235 km"),
        ("de_DE", "1.235 km"),
        ("en_CA", "1,235 km"),
    ])
    func `the locale's measurement system picks miles or kilometres`(locale: String, expected: String) {
        let text = DistanceFormat.text(distance, locale: Locale(identifier: locale), fractionDigits: 0)

        #expect(text.replacing("\u{00A0}", with: " ") == expected)
    }

    @Test func `the screen picks the precision`() {
        let text = DistanceFormat.text(distance, locale: Locale(identifier: "en_US"), fractionDigits: 1)

        #expect(text.replacing("\u{00A0}", with: " ") == "767.1 mi")
    }

    @Test func `a short distance stays in the chosen unit`() {
        let short = Measurement(value: 120, unit: UnitLength.meters)

        let text = DistanceFormat.text(short, locale: Locale(identifier: "en_US"), fractionDigits: 1)

        #expect(text.replacing("\u{00A0}", with: " ") == "0.1 mi")
    }
}

/// ADR-0034: a distance is entered as a whole number in km or mi, by the same rule.
struct `Distance entry` {
    @Test(arguments: [
        ("en_US", UnitLength.miles),
        ("en_GB", .miles),
        ("en_GB@measure=metric", .kilometers),
        ("de_DE", .kilometers),
        ("en_CA", .kilometers),
    ])
    func `the locale's measurement system picks the unit typed`(locale: String, unit: UnitLength) {
        #expect(DistanceFormat.unit(for: Locale(identifier: locale)) == unit)
    }

    @Test(arguments: [
        ("en_US", UnitLength.miles, "mi"),
        ("en_GB@measure=metric", .kilometers, "km"),
        ("de_DE", .kilometers, "km"),
    ])
    func `the unit beside the field is its abbreviation`(locale: String, unit: UnitLength, expected: String) {
        #expect(DistanceFormat.unitText(unit, locale: Locale(identifier: locale)) == expected)
    }
}
