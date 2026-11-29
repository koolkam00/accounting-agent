import Core
import Foundation

/// Counts the runner's passes through the picture while recording outdoors, so the recording can stop by itself.
///
/// A pass is: the runner is seen, travels at least `minimumTravelShare` of the picture width, and is then not
/// seen for `exitGapSeconds`. Someone who only leans into the edge of the picture, or a detection that flickers
/// for a frame, is not a pass.
public struct PassCounter: Sendable, Equatable {
    /// Time with nobody in view that ends a pass.
    public static let defaultExitGapSeconds: TimeInterval = 0.4
    /// Sideways travel a pass must cover, as a share of the picture width.
    public static let defaultMinimumTravelShare = 0.4

    public let exitGapSeconds: TimeInterval
    public let minimumTravelShare: Double
    public private(set) var completedPasses = 0
    private var current: Sighting?

    private struct Sighting: Sendable, Equatable {
        var minX: Double
        var maxX: Double
        var lastSeen: TimeInterval
    }

    public init(exitGapSeconds: TimeInterval = PassCounter.defaultExitGapSeconds,
                minimumTravelShare: Double = PassCounter.defaultMinimumTravelShare) {
        self.exitGapSeconds = max(0, exitGapSeconds)
        self.minimumTravelShare = max(0, minimumTravelShare)
    }

    /// Feeds one live-pose reading. Returns `true` exactly when this reading completes a pass.
    /// - Parameters:
    ///   - runnerX: the runner's horizontal position (hip or mean joint x) in pixels; `nil` when nobody is in view.
    ///   - frameWidth: picture width in pixels.
    ///   - time: seconds on the capture clock.
    public mutating func update(runnerX: Double?, frameWidth: Double, at time: TimeInterval) -> Bool {
        if let runnerX, runnerX.isFinite {
            if var sighting = current {
                sighting.minX = min(sighting.minX, runnerX)
                sighting.maxX = max(sighting.maxX, runnerX)
                sighting.lastSeen = time
                current = sighting
            } else {
                current = Sighting(minX: runnerX, maxX: runnerX, lastSeen: time)
            }
            return false
        }
        // A hair of slack: frame timestamps are sums of binary fractions (3.0 + 0.4 − 3.0 is just under 0.4).
        guard let sighting = current, time - sighting.lastSeen >= exitGapSeconds - 1e-9 else { return false }
        current = nil
        guard frameWidth > 0, (sighting.maxX - sighting.minX) / frameWidth >= minimumTravelShare else { return false }
        completedPasses += 1
        return true
    }

    /// Forgets everything, including a pass in progress.
    public mutating func reset() {
        completedPasses = 0
        current = nil
    }
}
