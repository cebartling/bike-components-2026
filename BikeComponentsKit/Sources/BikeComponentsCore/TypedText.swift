import Foundation

/// Text the user typed as Core keeps it: trimmed at its ends, with an empty value as `nil`
/// (ADR-0026's bike name, ADR-0034's component and service-record fields).
func typedText(_ text: String?) -> String? {
    let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed?.isEmpty == true ? nil : trimmed
}
