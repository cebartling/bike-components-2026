import Foundation

/// What a save or rename of an existing bike did (ADR-0031). A bike that is gone isn't a
/// failure: it was deleted, on this device or another, or merged away, and nothing is inserted.
public enum BikeSaveOutcome: Sendable, Equatable {
    /// The stored bike now has the saved gear ID and name, or the new name.
    case saved
    /// No bike has that `UUID`, so nothing was saved.
    case gone
}
