import Foundation

/// The one way views show a distance (ADR-0018): miles when the locale's measurement system is
/// US or UK (the UK gets miles unless the Measurement System setting is metric), else
/// kilometres. `usage: .asProvided` keeps short distances in that unit instead of switching to
/// feet or metres, and each screen passes the precision it needs.
enum DistanceFormat {
    static func text(_ distance: Measurement<UnitLength>, locale: Locale, fractionDigits: Int) -> String {
        let unit: UnitLength = [.us, .uk].contains(locale.measurementSystem) ? .miles : .kilometers
        return distance.converted(to: unit).formatted(
            .measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(fractionDigits)),
            )
            .locale(locale),
        )
    }
}
