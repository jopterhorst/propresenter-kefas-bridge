import Foundation

/// When to try the ProPresenter stream again. A successful connection resets the count, so a
/// stream that ran for hours and then dropped gets all its attempts again.
public struct ReconnectPolicy: Sendable, Equatable {
    public enum Decision: Sendable, Equatable {
        case retry(after: Duration, failure: Int, of: Int)
        case giveUp(after: Int)
    }

    public let maxAttempts: Int
    public let delay: Duration
    public private(set) var failures = 0

    public init(maxAttempts: Int, delay: Duration) {
        self.maxAttempts = max(1, maxAttempts)
        self.delay = delay
    }

    public mutating func recordSuccess() {
        failures = 0
    }

    /// With 3 attempts: the first and second failures retry, the third stops the bridge.
    public mutating func recordFailure() -> Decision {
        failures += 1
        if failures >= maxAttempts {
            return .giveUp(after: failures)
        }
        return .retry(after: delay, failure: failures, of: maxAttempts)
    }
}
