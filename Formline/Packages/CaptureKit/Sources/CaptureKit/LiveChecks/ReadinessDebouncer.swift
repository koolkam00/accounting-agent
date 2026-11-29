import Foundation

/// Holds the "all blocking checks pass" verdict for a moment before declaring the capture ready, so one lucky
/// frame cannot start the calibration. Losing readiness is immediate.
public struct ReadinessDebouncer: Sendable, Equatable {
    /// How long the checks must pass without a break, seconds.
    public static let defaultHoldSeconds = 0.75

    public let holdSeconds: TimeInterval
    private var passingSince: TimeInterval?

    public init(holdSeconds: TimeInterval = ReadinessDebouncer.defaultHoldSeconds) {
        self.holdSeconds = holdSeconds.isFinite ? max(0, holdSeconds) : Self.defaultHoldSeconds
    }

    /// Feeds one evaluation.
    /// - Parameters:
    ///   - results: the evaluator's output. An empty list is never ready.
    ///   - time: seconds on the capture clock (frame timestamps). Time running backwards restarts the hold.
    public mutating func update(results: [LiveCheckResult], at time: TimeInterval) -> CaptureReadiness {
        var readiness = CaptureReadiness(results: results)
        guard readiness.isPassingNow, time.isFinite else {
            passingSince = nil
            readiness.isReady = false
            return readiness
        }
        if let since = passingSince, time < since { passingSince = nil }
        let since = passingSince ?? time
        passingSince = since
        readiness.heldSeconds = time - since
        readiness.isReady = readiness.heldSeconds >= holdSeconds
        return readiness
    }

    /// Forgets how long the checks have been passing.
    public mutating func reset() {
        passingSince = nil
    }
}
