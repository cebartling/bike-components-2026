import os

extension Logger {
    /// The Strava adapter's one category (ADR-0016).
    static let strava = Logger(subsystem: "com.pintailconsultingllc.BikeComponents", category: "Strava")
}
