import Foundation

enum DeliveryError: Error, Equatable, LocalizedError {
    case badURL
    case http(status: Int, body: String, retryAfter: TimeInterval?)
    case transport(String, retryable: Bool)
    case folderMissing
    case file(String)

    var errorDescription: String? {
        switch self {
        case .badURL: "The webhook URL isn't a valid http(s) URL."
        case let .http(status, body, _):
            body.isEmpty ? "HTTP \(status)" : "HTTP \(status): \(body.prefix(200))"
        case let .transport(message, _): message
        case .folderMissing: "Pick a folder first (or pick it again; access may have expired)."
        case let .file(message): message
        }
    }

    var isRetryable: Bool {
        switch self {
        case let .http(status, _, _): RetryPolicy.isRetryable(status: status)
        case let .transport(_, retryable): retryable
        case .badURL, .folderMissing, .file: false
        }
    }
}

/// Exponential backoff with jitter: 1s, 2s, 4s, ... capped, honoring Retry-After when the server sends one.
struct RetryPolicy: Sendable {
    var maxAttempts = 4
    var baseDelay: TimeInterval = 1
    var maxDelay: TimeInterval = 30
    /// Fraction of the delay added or removed at random (0.2 = ±20%).
    var jitter: Double = 0.2

    static func isRetryable(status: Int) -> Bool {
        status == 408 || status == 425 || status == 429 || (500...599).contains(status)
    }

    /// Delay before attempt `attempt + 1`, after `attempt` (1-based) failed. `random` returns 0..<1.
    func delay(afterAttempt attempt: Int, retryAfter: TimeInterval? = nil, random: () -> Double = { Double.random(in: 0..<1) }) -> TimeInterval {
        if let retryAfter, retryAfter >= 0 { return min(retryAfter, maxDelay) }
        let exp = baseDelay * pow(2, Double(max(0, attempt - 1)))
        let capped = min(exp, maxDelay)
        let spread = capped * jitter * (random() * 2 - 1)
        return max(0, min(maxDelay, capped + spread))
    }

    /// Runs `operation` until it succeeds, a non-retryable error is thrown, or attempts run out.
    func run<T>(sleep: (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
                random: () -> Double = { Double.random(in: 0..<1) },
                _ operation: (Int) async throws -> T) async throws -> T {
        var attempt = 1
        while true {
            do {
                return try await operation(attempt)
            } catch let error as DeliveryError {
                guard error.isRetryable, attempt < maxAttempts else { throw error }
                var retryAfter: TimeInterval?
                if case let .http(_, _, ra) = error { retryAfter = ra }
                try await sleep(delay(afterAttempt: attempt, retryAfter: retryAfter, random: random))
                attempt += 1
            }
        }
    }
}
