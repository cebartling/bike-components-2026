import Foundation

/// The one way views show a distance (ADR-0018): miles when the locale's measurement system is
/// US or UK (the UK gets miles unless the Measurement System setting is metric), else
/// kilometres. `usage: .asProvided` keeps short distances in that unit instead of switching to
/// feet or metres, and each screen passes the precision it needs.
enum DistanceFormat {
    static func text(_ distance: Measurement<UnitLength>, locale: Locale, fractionDigits: Int) -> String {
        distance.converted(to: unit(for: locale)).formatted(
            .measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(fractionDigits)),
            )
            .locale(locale),
        )
    }

    /// The unit distances are shown in, and typed in: a distance field is a whole number in this
    /// unit, stored in it (ADR-0034).
    static func unit(for locale: Locale) -> UnitLength {
        [.us, .uk].contains(locale.measurementSystem) ? .miles : .kilometers
    }

    /// The unit's abbreviation, shown beside a distance field. Foundation's format styles only
    /// format a unit with a value, so this uses its measurement formatter.
    static func unitText(_ unit: UnitLength, locale: Locale) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitStyle = .short
        return formatter.string(from: unit)
    }
}
