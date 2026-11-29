import Foundation

/// Scores how still the phone is from the gyroscope: the root-mean-square rotation rate over a short sliding
/// window, mapped to 0…1 (1 = motionless, 0 = at or beyond `rotationRateForZeroSteadiness`).
///
/// A phone propped on something solid reads a few thousandths of a radian per second (score ≈ 0.99); a phone
/// in the hand reads 0.05–0.3 rad/s. The same score feeds the "phone steady" live check while setting up and,
/// averaged over the recording, the steadiness term of `CaptureQuality`.
public struct SteadinessTracker: Sendable, Equatable {
    /// Length of the sliding window, seconds.
    public static let defaultWindowSeconds = 1.0
    /// RMS rotation rate (rad/s) at which the score reaches 0: about 20° per second.
    public static let defaultRotationRateForZeroSteadiness = 0.35

    public let windowSeconds: Double
    public let rotationRateForZeroSteadiness: Double
    private var window: [Entry] = []

    private struct Entry: Sendable, Equatable {
        var time: TimeInterval
        var squaredRate: Double
    }

    public init(windowSeconds: Double = SteadinessTracker.defaultWindowSeconds,
                rotationRateForZeroSteadiness: Double = SteadinessTracker.defaultRotationRateForZeroSteadiness) {
        self.windowSeconds = windowSeconds.isFinite && windowSeconds > 0 ? windowSeconds : Self.defaultWindowSeconds
        self.rotationRateForZeroSteadiness = rotationRateForZeroSteadiness.isFinite && rotationRateForZeroSteadiness > 0
            ? rotationRateForZeroSteadiness : Self.defaultRotationRateForZeroSteadiness
    }

    /// Adds one gyroscope reading and returns the score for the window ending at it.
    /// - Parameters:
    ///   - rotationRate: magnitude of the rotation rate, rad/s. Non-finite readings are ignored.
    ///   - timestamp: seconds on any monotonic clock. A reading older than the newest one restarts the window.
    @discardableResult
    public mutating func add(rotationRate: Double, at timestamp: TimeInterval) -> Double {
        guard rotationRate.isFinite, timestamp.isFinite else { return steadiness }
        if let newest = window.last, timestamp < newest.time { window.removeAll() }
        window.append(Entry(time: timestamp, squaredRate: rotationRate * rotationRate))
        let cutoff = timestamp - windowSeconds
        if let firstKept = window.firstIndex(where: { $0.time > cutoff }), firstKept > 0 {
            window.removeFirst(firstKept)
        }
        return steadiness
    }

    /// RMS rotation rate over the current window, rad/s. `nil` before the first reading.
    public var rootMeanSquareRotationRate: Double? {
        guard !window.isEmpty else { return nil }
        let sum = window.reduce(0) { $0 + $1.squaredRate }
        return (sum / Double(window.count)).squareRoot()
    }

    /// 0…1; 1 before any reading has arrived (nothing has been seen to move).
    public var steadiness: Double {
        guard let rate = rootMeanSquareRotationRate else { return 1 }
        return Self.steadiness(forRotationRate: rate, zeroAt: rotationRateForZeroSteadiness)
    }

    /// The score for a given RMS rotation rate: `1 − rate / zeroAt`, clamped to 0…1.
    public static func steadiness(forRotationRate rate: Double,
                                  zeroAt: Double = SteadinessTracker.defaultRotationRateForZeroSteadiness) -> Double {
        guard rate.isFinite, zeroAt > 0 else { return 0 }
        return min(1, max(0, 1 - abs(rate) / zeroAt))
    }

    /// Forgets every reading.
    public mutating func reset() {
        window.removeAll()
    }
}
