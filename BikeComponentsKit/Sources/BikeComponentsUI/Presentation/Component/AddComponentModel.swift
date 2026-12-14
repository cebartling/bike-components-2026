import BikeComponentsCore
import Foundation
import Observation

/// The add-component sheet (ADR-0034): a new component's kind, fields and service interval,
/// installed on a bike at a time defaulting to now, or added as a spare. A bike that is gone by
/// the time it saves is said so, and nothing is added.
@Observable
public final class AddComponentModel {
    /// Where the new component goes.
    public enum Target: Equatable {
        /// Installed on the bike, from `installed`.
        case bike(UUID)
        /// A spare, on no bike: `installed` isn't used.
        case spare
    }

    /// A failed add, for the sheet's alert (ADR-0011).
    enum Failure: Equatable {
        /// The bike was deleted, on this device or another, or merged away, so nothing was added.
        case bikeGone
        /// Core's install rule refused the installation time.
        case refused(ComponentRuleError)
        case repository(RepositoryError)
    }

    let target: Target
    var kind = ComponentKind.chain
    /// Bound to the sheet's text fields. Trimmed when saved; empty is no value (ADR-0034).
    var name = ""
    var brand = ""
    var model = ""
    var notes = ""
    var hasPurchaseDate = false
    /// Kept only when `hasPurchaseDate` is on.
    var purchased: Date
    /// When the component went on the bike, now by default. Backdating is how a part already on
    /// the bike gets its earlier rides (ADR-0034). Not used for a spare.
    var installed: Date
    /// The interval's measures as typed, each a whole number or empty for no measure
    /// (ADR-0034). Text, so what is typed reaches the model before Add is tapped, and anything
    /// but a whole number is refused rather than read as the number it starts with (ADR-0035).
    /// The distance is in the unit the view shows beside it.
    var intervalDistance = ""
    var intervalRideHours = ""
    var intervalMonths = ""
    private(set) var isAdding = false
    private(set) var failure: Failure?

    /// Made once, so a repeated tap or a retried save adds the component once (ADR-0034).
    private let componentID = UUID()
    private let componentRepository: any ComponentRepository
    private let now: () -> Date

    public init(target: Target, componentRepository: any ComponentRepository, now: @escaping () -> Date) {
        self.target = target
        self.componentRepository = componentRepository
        self.now = now
        let date = now()
        purchased = date
        installed = date
    }

    /// Whether the interval's fields make an interval or none: a measure typed must be a whole
    /// number above zero. The distance's unit doesn't change that.
    var intervalIsValid: Bool {
        interval(distanceUnit: .kilometers) != .invalid
    }

    var canAdd: Bool {
        intervalIsValid && !isAdding
    }

    /// Adds the component, its distance measure in `distanceUnit`, and answers whether the sheet
    /// closes (`if await model.add(…) { dismiss() }`, ADR-0014).
    func add(distanceUnit: UnitLength) async -> Bool {
        guard !isAdding else { return false }
        let interval: ServiceInterval?
        switch self.interval(distanceUnit: distanceUnit) {
        case .none: interval = nil
        case let .valid(valid): interval = valid
        case .invalid: return false
        }
        failure = nil
        isAdding = true
        defer { isAdding = false }
        let component = Component(
            id: componentID,
            kind: kind,
            name: name,
            brand: brand,
            model: model,
            notes: notes,
            purchased: hasPurchaseDate ? purchased : nil,
            retired: nil,
            interval: interval,
        )
        var history = ComponentHistory(component: component, installations: [], serviceRecords: [])
        if case let .bike(bikeID) = target {
            do throws(ComponentRuleError) {
                try history.install(on: bikeID, at: installed, now: now())
            } catch {
                failure = .refused(error)
                return false
            }
        }
        do throws(RepositoryError) {
            switch try await componentRepository.add(history) {
            case .added:
                return true
            case .bikeGone:
                failure = .bikeGone
                return false
            }
        } catch {
            failure = .repository(error)
            return false
        }
    }

    /// The alert was closed.
    func dismissFailure() {
        failure = nil
    }

    private enum IntervalEntry: Equatable {
        /// No field typed: the component isn't tracked.
        case none
        case valid(ServiceInterval)
        case invalid
    }

    /// What a whole-number field holds.
    private enum WholeNumber: Equatable {
        case empty
        case number(Int)
        /// Anything but digits, spaces around them aside, or a number too large for an `Int`.
        case invalid

        init(_ text: String) {
            let digits = text.trimmingCharacters(in: .whitespaces)
            if digits.isEmpty {
                self = .empty
            } else if digits.allSatisfy({ ("0" ... "9").contains($0) }), let number = Int(digits) {
                self = .number(number)
            } else {
                self = .invalid
            }
        }

        var value: Int? {
            guard case let .number(number) = self else { return nil }
            return number
        }
    }

    private func interval(distanceUnit: UnitLength) -> IntervalEntry {
        let distance = WholeNumber(intervalDistance)
        let hours = WholeNumber(intervalRideHours)
        let months = WholeNumber(intervalMonths)
        let fields = [distance, hours, months]
        guard !fields.contains(.invalid) else { return .invalid }
        guard fields.contains(where: { $0 != .empty }) else { return .none }
        var rideTime: Duration?
        if let hours = hours.value {
            // More hours than a duration holds would trap: no valid measure either.
            let (seconds, overflow) = Int64(hours).multipliedReportingOverflow(by: 3600)
            guard !overflow else { return .invalid }
            rideTime = .seconds(seconds)
        }
        let interval = ServiceInterval(
            distance: distance.value.map { Measurement(value: Double($0), unit: distanceUnit) },
            rideTime: rideTime,
            months: months.value,
        )
        return interval.map(IntervalEntry.valid) ?? .invalid
    }
}
