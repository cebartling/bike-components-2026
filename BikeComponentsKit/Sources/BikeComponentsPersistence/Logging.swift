import os

extension Logger {
    /// The persistence adapter's one category (ADR-0016).
    static let persistence = Logger(subsystem: "com.pintailconsultingllc.BikeComponents", category: "Persistence")
}
