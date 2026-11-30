import Foundation
import Testing

/// Runs `body` with a new, empty directory under the temporary directory, then removes it,
/// recording a failed removal as a test issue (ADR-0012).
func withTemporaryDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer {
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            Issue.record("Couldn't remove \(directory.lastPathComponent): \(error.localizedDescription)")
        }
    }
    return try await body(directory)
}
