import BikeComponentsCore
import Foundation

extension StravaBike {
    /// How screens list Strava bikes: the primary bike first, then by name, case-insensitive
    /// and numeric.
    static func listOrder(_ lhs: StravaBike, _ rhs: StravaBike) -> Bool {
        if lhs.isPrimary != rhs.isPrimary {
            return lhs.isPrimary
        }
        return lhs.name.compare(rhs.name, options: [.caseInsensitive, .numeric]) == .orderedAscending
    }
}
