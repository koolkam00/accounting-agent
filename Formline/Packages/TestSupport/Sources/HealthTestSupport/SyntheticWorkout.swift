import Core
import Foundation

/// One step-count sample as HealthKit stores it: a number of steps over a time interval.
/// There is no cadence type in HealthKit; cadence has to be worked out from these (spec §4.5, W1).
public struct SyntheticStepCountSample: Sendable, Equatable, Hashable {
    /// Seconds from workout start.
    public var start: TimeInterval
    /// Seconds from workout start; later than `start`.
    public var end: TimeInterval
    /// Steps counted in the interval (both feet).
    public var steps: Double

    /// Creates a step-count sample.
    public init(start: TimeInterval, end: TimeInterval, steps: Double) {
        self.start = start
        self.end = end
        self.steps = steps
    }

    /// Length of the interval in seconds.
    public var duration: TimeInterval { end - start }
    /// Centre of the interval.
    public var midpoint: TimeInterval { (start + end) / 2 }
    /// Steps per minute over the interval; `nil` for an empty interval.
    public var cadence: Double? { duration > 0 ? steps / duration * 60 : nil }
}

/// What was planted in a synthetic workout. Small enough to travel inside fixture files.
public struct SyntheticWorkoutTruth: Codable, Sendable, Equatable {
    /// Planted start→finish change of each modelled metric at constant pace and grade, canonical units.
    public var drift: [MetricID: Double]
    /// Kilometre at which the drift begins; `nil` when it grows from the first second.
    public var driftOnsetKilometer: Double?
    /// The same onset as seconds from the start.
    public var driftOnsetSeconds: TimeInterval?

    /// Creates a truth record.
    public init(drift: [MetricID: Double], driftOnsetKilometer: Double? = nil, driftOnsetSeconds: TimeInterval? = nil) {
        self.drift = drift
        self.driftOnsetKilometer = driftOnsetKilometer
        self.driftOnsetSeconds = driftOnsetSeconds
    }
}

/// A generated running workout: what a Watch would have written to Health, plus the truth behind it.
public struct SyntheticWorkout: Sendable, Equatable, Identifiable {
    /// The workout as `HealthDataSource.runningWorkouts` reports it.
    public var summary: WorkoutSummary
    /// Samples of W2–W6 and W5 speed, ascending in time. A metric that was not recorded is absent or empty.
    /// W1 cadence is NOT here: it arrives as `stepCounts`.
    public var samples: [MetricID: [TimedSample]]
    /// Step-count samples, ascending and non-overlapping.
    public var stepCounts: [SyntheticStepCountSample]
    /// Grade (fraction) from the route; empty when the workout has no route.
    public var grade: [TimedSample]
    /// What was planted.
    public var truth: SyntheticWorkoutTruth

    /// Creates a workout from its parts.
    public init(summary: WorkoutSummary, samples: [MetricID: [TimedSample]], stepCounts: [SyntheticStepCountSample],
                grade: [TimedSample], truth: SyntheticWorkoutTruth) {
        self.summary = summary
        self.samples = samples
        self.stepCounts = stepCounts
        self.grade = grade
        self.truth = truth
    }

    /// The workout's id.
    public var id: UUID { summary.id }

    /// Cadence in steps per minute, one sample per step-count sample at its midpoint: the count ÷ its duration.
    public var cadenceSamples: [TimedSample] {
        stepCounts.compactMap { sample in
            sample.cadence.map { TimedSample(t: sample.midpoint, value: $0) }
        }
    }

    /// Samples of any Watch metric in its canonical unit. W1 is derived from the step counts.
    public func samples(for metric: MetricID) -> [TimedSample] {
        metric == .watchCadence ? cadenceSamples : (samples[metric] ?? [])
    }
}

/// A generated workout with the extra facts only the generator knows (never stored in fixture files).
public struct SyntheticWorkoutDetail: Sendable, Equatable {
    /// The workout.
    public var workout: SyntheticWorkout
    /// The configuration's models, as used (coefficients, noise, outliers).
    public var models: [MetricID: WatchMetricModel]
    /// The exact (fractional-step) cadence behind each step-count sample, at the sample's midpoint.
    public var exactCadence: [TimedSample]
    /// The true speed, without measurement noise, at each speed sample's time.
    public var trueSpeed: [TimedSample]
    /// How many samples of each metric carry an outlier.
    public var outlierCounts: [MetricID: Int]
    /// Where each metric's missing stretches landed, seconds from start.
    public var missingStretches: [MetricID: [ClosedRange<TimeInterval>]]
}

/// Why a configuration cannot be generated.
public enum SyntheticWorkoutError: Error, Equatable, Sendable {
    /// The configuration is not usable; the text says which field.
    case invalidConfiguration(String)
}
