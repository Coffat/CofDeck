import Foundation

public struct ReconnectPolicy: Sendable, Equatable {
    public let baseDelaySeconds: TimeInterval
    public let maxDelaySeconds: TimeInterval
    public let jitterRatio: Double

    public init(
        baseDelaySeconds: TimeInterval = 1.0,
        maxDelaySeconds: TimeInterval = 60.0,
        jitterRatio: Double = 0.2
    ) {
        let clampedBase = max(0.1, baseDelaySeconds)
        self.baseDelaySeconds = clampedBase
        self.maxDelaySeconds = max(clampedBase, maxDelaySeconds)
        self.jitterRatio = min(0.5, max(0.0, jitterRatio))
    }
}

public actor ReconnectCoordinator {
    private let policy: ReconnectPolicy
    private var attempt: Int = 0

    public init(policy: ReconnectPolicy = ReconnectPolicy()) {
        self.policy = policy
    }

    public var currentAttempt: Int { attempt }

    /// Computes next exponential backoff delay with bounded symmetric jitter.
    /// Pass `jitterSample` in `-1.0...1.0` for deterministic testing.
    public func nextDelay(jitterSample: Double? = nil) -> TimeInterval {
        let exponent = min(Double(attempt), 16.0)
        let raw = min(policy.maxDelaySeconds, policy.baseDelaySeconds * pow(2.0, exponent))
        attempt += 1

        let sample = jitterSample.map { min(1.0, max(-1.0, $0)) } ?? Double.random(in: -1.0...1.0)
        let jittered = raw * (1.0 + sample * policy.jitterRatio)
        return max(0.05, min(policy.maxDelaySeconds * (1.0 + policy.jitterRatio), jittered))
    }

    public func reset() {
        attempt = 0
    }
}

public enum SequenceGapReason: String, Codable, Sendable, Equatable {
    case skipped
    case reset
}

public enum SequenceSyncDecision: Sendable, Equatable {
    case accepted(sequence: UInt64)
    case duplicate(sequence: UInt64)
    case resyncRequired(expected: UInt64, received: UInt64, reason: SequenceGapReason)
}

/// Detects sequence gaps or resets and enforces snapshot resync without replaying actions.
public actor SequenceGapDetector {
    public private(set) var lastSequence: UInt64?
    public let replaysActionsOnReconnect: Bool = false

    public init(baselineSequence: UInt64? = nil) {
        self.lastSequence = baselineSequence
    }

    public func observe(sequence: UInt64) -> SequenceSyncDecision {
        guard sequence > 0 else {
            let expected = (lastSequence ?? 0) &+ 1
            return .resyncRequired(expected: expected, received: sequence, reason: .reset)
        }
        guard let previous = lastSequence else {
            if sequence == 1 {
                lastSequence = 1
                return .accepted(sequence: 1)
            }
            return .resyncRequired(expected: 1, received: sequence, reason: .skipped)
        }
        if sequence == previous &+ 1 {
            lastSequence = sequence
            return .accepted(sequence: sequence)
        }
        if sequence == previous {
            return .duplicate(sequence: sequence)
        }
        if sequence > previous &+ 1 {
            return .resyncRequired(expected: previous &+ 1, received: sequence, reason: .skipped)
        }
        return .resyncRequired(expected: previous &+ 1, received: sequence, reason: .reset)
    }

    public func reset(to baselineSequence: UInt64?) {
        self.lastSequence = baselineSequence
    }
}
