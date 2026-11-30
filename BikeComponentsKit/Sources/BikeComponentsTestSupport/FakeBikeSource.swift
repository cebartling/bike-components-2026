import BikeComponentsCore
import Synchronization

/// An in-memory `BikeSource` that answers every call with the same bikes or error.
package final class FakeBikeSource: BikeSource {
    private let answer: Result<[StravaBike], SourceError>
    private let calls = Mutex(0)

    package init(bikes: [StravaBike]) {
        answer = .success(bikes)
    }

    package init(failingWith error: SourceError) {
        answer = .failure(error)
    }

    package var callCount: Int {
        calls.withLock { $0 }
    }

    package func bikes() async throws(SourceError) -> [StravaBike] {
        calls.withLock { $0 += 1 }
        return try answer.get()
    }
}
