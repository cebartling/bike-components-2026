import BikeComponentsStrava
import Foundation
import Synchronization
import Testing

/// An in-memory `HTTPTransport` that answers by method, path and query, and records every
/// request (ADR-0011).
final class FakeHTTPTransport: HTTPTransport {
    enum Answer: Sendable {
        case response(status: Int, body: Data = Data(), headers: [String: String] = [:])
        case failure(any Error & Sendable)
        /// Cancels the calling task, then answers, as a request cancelled in flight would.
        indirect case cancellingCaller(Answer)
    }

    private struct State {
        var answers: [String: [Answer]]
        var requests: [URLRequest] = []
    }

    private let state: Mutex<State>

    /// `answers` are keyed by `"<METHOD> <path>"`, plus `"?<query>"` when there is one. Each
    /// request to a key takes its next answer, and the last one repeats.
    init(answers: [String: [Answer]]) {
        state = Mutex(State(answers: answers))
    }

    /// Every request, in order.
    var requests: [URLRequest] {
        state.withLock { $0.requests }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = Self.key(for: request)
        let answer = state.withLock { state -> Answer? in
            state.requests.append(request)
            guard var queue = state.answers[key], let first = queue.first else { return nil }
            if queue.count > 1 {
                queue.removeFirst()
                state.answers[key] = queue
            }
            return first
        }
        guard let answer else {
            Issue.record("No answer for \(key)")
            throw URLError(.unsupportedURL)
        }
        return try respond(answer, to: request)
    }

    private func respond(_ answer: Answer, to request: URLRequest) throws -> (Data, HTTPURLResponse) {
        switch answer {
        case let .response(status, body, headers):
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers),
            )
            return (body, response)
        case let .failure(error):
            throw error
        case let .cancellingCaller(next):
            withUnsafeCurrentTask { $0?.cancel() }
            return try respond(next, to: request)
        }
    }

    private static func key(for request: URLRequest) -> String {
        let method = request.httpMethod ?? "GET"
        guard let url = request.url else { return method }
        let query = url.query(percentEncoded: true).map { "?\($0)" } ?? ""
        return "\(method) \(url.path(percentEncoded: true))\(query)"
    }
}

/// A sleep that records each duration and returns at once, or throws `CancellationError` to
/// cancel the wait (ADR-0011).
final class RecordingSleep: Sendable {
    private let recorded = Mutex<[Duration]>([])
    private let cancels: Bool

    init(cancels: Bool) {
        self.cancels = cancels
    }

    var durations: [Duration] {
        recorded.withLock { $0 }
    }

    func sleep(_ duration: Duration) async throws {
        recorded.withLock { $0.append(duration) }
        if cancels {
            throw CancellationError()
        }
    }
}
