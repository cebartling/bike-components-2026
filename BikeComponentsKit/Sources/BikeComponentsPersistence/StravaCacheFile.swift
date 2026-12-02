import BikeComponentsCore
import Foundation
import os

/// This device's cache of Strava data behind `StravaCache`: one JSON file (ADR-0024, ADR-0025).
///
/// Each write reads the file, applies `StravaSnapshot`'s rule and replaces the file atomically,
/// so a failed write leaves the cache as it was. The actor runs one call at a time, off the
/// caller's actor (ADR-0005). The composition root puts the file in Caches, which device
/// backups leave out. A missing file is an empty cache; a file that doesn't decode, or has
/// another format version, is deleted and the cache starts empty (no migrations).
public actor StravaCacheFile: StravaCache {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func load() throws(RepositoryError) -> StravaSnapshot {
        try read()
    }

    public func saveBikes(_ bikes: [StravaBike], seenBy: Date) throws(RepositoryError) {
        try update("saveBikes") { $0.saveBikes(bikes, seenBy: seenBy) }
    }

    public func saveRides(_ rides: [StravaActivity], seenBy: Date, resumeBefore: Date) throws(RepositoryError) {
        try update("saveRides") { $0.saveRides(rides, seenBy: seenBy, resumeBefore: resumeBefore) }
    }

    public func completeSync(startedAt: Date) throws(RepositoryError) {
        try update("completeSync") { $0.completeSync(startedAt: startedAt) }
    }

    public func purge(olderThan cutoff: Date) throws(RepositoryError) {
        try update("purge") { $0.purge(olderThan: cutoff) }
    }

    public func deleteAll() throws(RepositoryError) {
        try remove()
        Logger.persistence.notice("Strava cache deleted")
    }

    private func update(_ method: String, _ change: (inout StravaSnapshot) -> Void) throws(RepositoryError) {
        let started = ContinuousClock.now
        var snapshot = try read()
        change(&snapshot)
        let data: Data
        do {
            data = try JSONEncoder().encode(CacheFile(snapshot))
            try data.write(to: url, options: .atomic)
        } catch {
            throw failure("Cache write", error)
        }
        Logger.persistence.info("""
        Strava cache \(method, privacy: .public): \(snapshot.bikes.count, privacy: .public) bikes, \
        \(snapshot.rides.count, privacy: .public) rides, \(data.count, privacy: .public) bytes in \
        \(String(describing: ContinuousClock.now - started), privacy: .public)
        """)
    }

    private func read() throws(RepositoryError) -> StravaSnapshot {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return .empty
        } catch {
            throw failure("Cache read", error)
        }
        let decoder = JSONDecoder()
        let file: CacheFile
        do {
            file = try decoder.decode(CacheFile.self, from: data)
        } catch {
            // Only for a file the cache can't read: its version alone tells another format from a
            // damaged file. A file without a readable version is simply damaged.
            let version = try? decoder.decode(CacheFileHeader.self, from: data).version
            if let version, version != CacheFile.currentVersion {
                return try discard(because: Self.otherVersion(version))
            }
            return try discard(because: "doesn't decode (\(Self.decodingFailure(error)))")
        }
        guard file.version == CacheFile.currentVersion else {
            return try discard(because: Self.otherVersion(file.version))
        }
        return file.snapshot
    }

    private static func otherVersion(_ version: Int) -> String {
        "has format version \(version), not \(CacheFile.currentVersion)"
    }

    /// Where decoding stopped, like `DecodingError at rides[3].meters`: keys and indexes only,
    /// never a value (ADR-0016). At the current version this usually means a stored field changed
    /// without raising `CacheFile.currentVersion`.
    private static func decodingFailure(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return "\(type(of: error))" }
        let path: [any CodingKey] = switch error {
        case let .keyNotFound(key, context):
            context.codingPath + [key]
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
            context.codingPath
        @unknown default:
            []
        }
        let described = path.reduce(into: "") { result, key in
            if let index = key.intValue {
                result += "[\(index)]"
            } else {
                result += result.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return described.isEmpty ? "DecodingError" : "DecodingError at \(described)"
    }

    /// Deletes a file the cache can't use; the next sync refills it (ADR-0024).
    private func discard(because reason: String) throws(RepositoryError) -> StravaSnapshot {
        try remove()
        Logger.persistence.notice("Strava cache file \(reason, privacy: .public): deleted")
        return .empty
    }

    private func remove() throws(RepositoryError) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            // Already gone: a repeated delete succeeds.
        } catch {
            throw failure("Cache delete", error)
        }
    }

    /// Logs the failure once, where it is mapped to `storeFailed`, and returns it (ADR-0011,
    /// ADR-0016). Foundation's file errors are all `NSError`, so the detail names the error by
    /// its domain and code instead of its type.
    private func failure(_ operation: String, _ error: any Error) -> RepositoryError {
        let nsError = error as NSError
        Logger.persistence.error("""
        \(operation, privacy: .public): storeFailed \(nsError.domain, privacy: .public) \
        \(nsError.code, privacy: .public) \(error.localizedDescription, privacy: .private)
        """)
        return .storeFailed(detail: "\(operation): \(nsError.domain) \(nsError.code) \(error.localizedDescription)")
    }
}
