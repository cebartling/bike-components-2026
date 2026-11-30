import BikeComponentsCore
import Foundation

/// Decodes a response body. A failure is `unreadableResponse` naming the type and the coding
/// path that didn't decode, never a value from the body (ADR-0011).
func decodeResponse<T: Decodable>(_ type: T.Type, from data: Data) throws(SourceError) -> T {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    do {
        return try decoder.decode(type, from: data)
    } catch let error as DecodingError {
        let path = describe(codingPath(of: error))
        throw .unreadableResponse(detail: path.isEmpty ? "\(T.self)" : "\(T.self) at \(path)")
    } catch {
        // `JSONDecoder` throws only `DecodingError`; anything else still names the type.
        throw .unreadableResponse(detail: "\(T.self)")
    }
}

private func codingPath(of error: DecodingError) -> [any CodingKey] {
    switch error {
    case let .keyNotFound(key, context):
        context.codingPath + [key]
    case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
        context.codingPath
    @unknown default:
        []
    }
}

/// `[0].start_date`: array indexes in brackets, keys joined with dots.
private func describe(_ path: [any CodingKey]) -> String {
    path.reduce(into: "") { result, key in
        if let index = key.intValue {
            result += "[\(index)]"
        } else {
            result += result.isEmpty ? key.stringValue : ".\(key.stringValue)"
        }
    }
}
