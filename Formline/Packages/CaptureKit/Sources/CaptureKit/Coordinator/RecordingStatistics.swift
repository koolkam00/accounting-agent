import Core
import Foundation

/// What was observed about the phone and the runner, for the clip's metadata.
struct RecordingStatistics: Sendable, Equatable {
    private var steadinessSum = 0.0
    private var steadinessCount = 0
    private var gravitySum = Vector2.zero
    private var gravityCount = 0
    private var runnerShares: [Double] = []
    /// The most recent motion reading seen at any time (fallback when none arrived during the recording).
    private(set) var lastMotion: MotionSample?

    /// Remembers the latest reading whether or not the recording has started.
    mutating func observe(_ motion: MotionSample?) {
        if let motion { lastMotion = motion }
    }

    /// Adds one reading taken while recording.
    mutating func record(motion: MotionSample?, runnerHeightShare: Double?) {
        if let motion {
            if motion.steadiness.isFinite {
                steadinessSum += motion.steadiness
                steadinessCount += 1
            }
            if let down = motion.gravityDown, down.length > 0 {
                gravitySum = gravitySum + down.normalized
                gravityCount += 1
            }
        }
        if let runnerHeightShare, runnerHeightShare.isFinite { runnerShares.append(runnerHeightShare) }
    }

    /// Mean steadiness over the recording; `nil` when no reading arrived.
    var meanSteadiness: Double? {
        steadinessCount > 0 ? steadinessSum / Double(steadinessCount) : nil
    }

    /// Mean image-space gravity over the recording, falling back to the last reading before it. `nil` = unknown.
    var gravityDown: Vector2? {
        if gravityCount > 0, gravitySum.length > 0 { return gravitySum.normalized }
        return lastMotion?.gravityDown.flatMap { $0.length > 0 ? $0.normalized : nil }
    }

    var medianRunnerHeightShare: Double? { Stats.median(runnerShares) }
}
