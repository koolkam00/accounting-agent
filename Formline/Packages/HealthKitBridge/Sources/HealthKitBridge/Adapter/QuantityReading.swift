import Core
import Foundation

/// One quantity read from HealthKit, already converted to the metric's canonical unit and to seconds from
/// workout start. The HealthKit adapter produces these; everything after that is plain Swift.
struct QuantityReading: Sendable, Equatable {
    /// Seconds from workout start.
    var start: TimeInterval
    /// Seconds from workout start; equal to `start` for an instantaneous reading.
    var end: TimeInterval
    /// Canonical unit of the metric.
    var value: Double
}

/// Turns HealthKit readings into the `TimedSample`s the `HealthDataSource` port promises.
enum ReadingNormalizer {
    /// Samples at reading midpoints, ascending in time, inside the workout only.
    ///
    /// HealthKit condenses older workouts: runs of equal consecutive values (heart rate above all) are stored
    /// as ONE reading spanning the whole run of them. Such a long reading is spread back out as one sample per
    /// `spreadSeconds`, so a value that held for a minute weighs as a minute and not as a single instant.
    /// Non-finite readings and readings whose midpoint lies outside the workout are dropped.
    static func samples(from readings: [QuantityReading], workoutDuration: TimeInterval, spreadSeconds: TimeInterval = 10) -> [TimedSample] {
        guard workoutDuration > 0, workoutDuration.isFinite else { return [] }
        var samples: [TimedSample] = []
        samples.reserveCapacity(readings.count)
        for reading in readings where reading.start.isFinite && reading.end.isFinite && reading.value.isFinite && reading.end >= reading.start {
            let length = reading.end - reading.start
            let pieces = spreadSeconds > 0 && length > spreadSeconds ? min(100_000, Int((length / spreadSeconds).rounded(.up))) : 1
            let pieceLength = length / Double(pieces)
            for piece in 0..<pieces {
                let time = reading.start + (Double(piece) + 0.5) * pieceLength
                if time >= 0, time <= workoutDuration { samples.append(TimedSample(t: time, value: reading.value)) }
            }
        }
        return samples.sorted { $0.t < $1.t }
    }
}

/// Which `WorkoutKind` a HealthKit running workout is.
enum WorkoutKindRule {
    /// Indoor running workouts are treadmill runs; everything else is an outdoor run.
    /// `.race` is never inferred: HealthKit has no such fact, so only the runner can say a run was a race.
    static func kind(isIndoor: Bool?) -> WorkoutKind {
        isIndoor == true ? .treadmillRun : .outdoorRun
    }
}
