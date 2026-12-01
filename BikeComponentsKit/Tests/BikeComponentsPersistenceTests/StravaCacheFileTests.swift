import BikeComponentsCore
@testable import BikeComponentsPersistence
import BikeComponentsTestSupport
import Foundation
import Testing

private let syncStart = Date(timeIntervalSince1970: 1_777_723_650.5)

private func fileURL(in directory: URL) -> URL {
    directory.appending(path: "StravaCache.json")
}

/// What `call` threw, or `nil`.
private func failure(_ call: () async throws(RepositoryError) -> Void) async -> RepositoryError? {
    do throws(RepositoryError) {
        try await call()
        return nil
    } catch {
        return error
    }
}

private func setPermissions(_ permissions: Int, of directory: URL) throws {
    try FileManager.default.setAttributes(
        [.posixPermissions: permissions],
        ofItemAtPath: directory.path(percentEncoded: false),
    )
}

/// The detail of a `storeFailed`, or `nil` for anything else.
private func storeFailedDetail(_ error: RepositoryError?) -> String? {
    guard case let .storeFailed(detail) = error else { return nil }
    return detail
}

struct `Strava cache file` {
    @Test func `the cache outlives the instance that wrote it`() async throws {
        try await withTemporaryDirectory { directory in
            let writer = StravaCacheFile(url: fileURL(in: directory))
            try await writer.saveBikes([.fixture(gearID: "b1")], seenBy: syncStart)

            let loaded = try await StravaCacheFile(url: fileURL(in: directory)).load()

            #expect(loaded.bikes.keys.sorted() == ["b1"])
        }
    }

    /// Not JSON at all, and the current version with a body that doesn't decode.
    @Test(arguments: ["not a cache", #"{"version": 1}"#])
    func `a file that doesn't decode is deleted, and the cache is empty`(contents: String) async throws {
        try await withTemporaryDirectory { directory in
            let url = fileURL(in: directory)
            try Data(contents.utf8).write(to: url)

            let loaded = try await StravaCacheFile(url: url).load()

            #expect(loaded == .empty)
            #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }

    @Test func `a file of another format version is deleted, and the cache is empty`() async throws {
        try await withTemporaryDirectory { directory in
            let url = fileURL(in: directory)
            try await StravaCacheFile(url: url).saveBikes([.fixture(gearID: "b1")], seenBy: syncStart)
            var contents = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            contents["version"] = 2
            try JSONSerialization.data(withJSONObject: contents).write(to: url)

            let loaded = try await StravaCacheFile(url: url).load()

            #expect(loaded == .empty)
            #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }

    @Test func `a write after an unreadable file starts from empty`() async throws {
        try await withTemporaryDirectory { directory in
            let url = fileURL(in: directory)
            try Data("not a cache".utf8).write(to: url)
            let cache = StravaCacheFile(url: url)

            try await cache.saveBikes([.fixture(gearID: "b1")], seenBy: syncStart)

            #expect(try await cache.load().bikes.keys.sorted() == ["b1"])
        }
    }

    @Test func `a file that can't be read is storeFailed and is kept`() async throws {
        try await withTemporaryDirectory { directory in
            let url = fileURL(in: directory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            let cache = StravaCacheFile(url: url)

            let error = await failure { () async throws(RepositoryError) in _ = try await cache.load() }

            #expect(storeFailedDetail(error)?.hasPrefix("Cache read: NSCocoaErrorDomain 256 ") == true)
            #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }

    @Test func `a write that fails is storeFailed and keeps the cache as it was`() async throws {
        try await withTemporaryDirectory { directory in
            let cache = StravaCacheFile(url: fileURL(in: directory))
            try await cache.saveBikes([.fixture(gearID: "b1")], seenBy: syncStart)
            let saved = try await cache.load()
            // A read-only directory: the file can be read, but not replaced.
            try setPermissions(0o555, of: directory)
            defer {
                do {
                    try setPermissions(0o755, of: directory)
                } catch {
                    Issue.record("Couldn't make \(directory.lastPathComponent) writable: \(error.localizedDescription)")
                }
            }

            let error = await failure { () async throws(RepositoryError) in
                try await cache.saveBikes([.fixture(gearID: "b2")], seenBy: syncStart.addingTimeInterval(60))
            }

            #expect(storeFailedDetail(error)?.hasPrefix("Cache write: NSCocoaErrorDomain 513 ") == true)
            #expect(try await cache.load() == saved)
        }
    }

    @Test func `deleting everything removes the file`() async throws {
        try await withTemporaryDirectory { directory in
            let url = fileURL(in: directory)
            let cache = StravaCacheFile(url: url)
            try await cache.saveBikes([.fixture(gearID: "b1")], seenBy: syncStart)

            try await cache.deleteAll()

            #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }
}
