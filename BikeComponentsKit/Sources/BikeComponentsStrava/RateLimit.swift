import Foundation

/// When a `429` can be retried (ADR-0011): the next midnight UTC if a daily usage in the
/// headers has reached its limit, otherwise the next quarter hour (0, 15, 30 or 45 minutes past).
///
/// Each of `X-RateLimit-*` and `X-ReadRateLimit-*` holds "15-minute,daily" values. Headers that
/// are missing or don't parse count as not at the daily limit.
func rateLimitReset(of response: HTTPURLResponse, now: Date) -> Date {
    let dailyLimitReached = ["X-RateLimit", "X-ReadRateLimit"].contains { prefix in
        guard let limit = dailyValue(response.value(forHTTPHeaderField: "\(prefix)-Limit")),
              let usage = dailyValue(response.value(forHTTPHeaderField: "\(prefix)-Usage"))
        else { return false }
        return usage >= limit
    }
    // Unix time has no leap seconds, so UTC days and quarter hours are whole multiples.
    let interval: TimeInterval = dailyLimitReached ? 24 * 60 * 60 : 15 * 60
    let next = ((now.timeIntervalSince1970 / interval).rounded(.down) + 1) * interval
    return Date(timeIntervalSince1970: next)
}

/// The second of a header's two comma-separated values.
private func dailyValue(_ header: String?) -> Int? {
    guard let values = header?.split(separator: ","), values.count == 2 else { return nil }
    return Int(values[1].trimmingCharacters(in: .whitespaces))
}
