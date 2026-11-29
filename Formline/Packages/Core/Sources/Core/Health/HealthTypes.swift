import Foundation

/// "Same workout type" for Form Drift comparisons.
public enum WorkoutKind: String, Codable, Sendable, CaseIterable {
    case outdoorRun
    case treadmillRun
    case race
}

/// A running workout read from HealthKit. HealthKit-derived data is never synced; it is re-derived per device.
public struct WorkoutSummary: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var start: Date
    public var end: Date
    public var distanceMeters: Double?
    public var kind: WorkoutKind
    public var shoeID: UUID?

    public init(id: UUID, start: Date, end: Date, distanceMeters: Double?, kind: WorkoutKind, shoeID: UUID? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.distanceMeters = distanceMeters
        self.kind = kind
        self.shoeID = shoeID
    }

    public var durationSeconds: TimeInterval { end.timeIntervalSince(start) }
    public var distanceKilometers: Double? { distanceMeters.map { $0 / 1000 } }
    public static let halfMarathonMeters = 21_097.5
    /// Race reports apply to workouts ≥ 21.1 km.
    public var qualifiesForRaceReport: Bool { (distanceMeters ?? 0) >= 21_100 }
}

/// One sample of a workout series. `t` is seconds from workout start (sample midpoint).
public struct TimedSample: Codable, Sendable, Equatable, Hashable {
    public var t: TimeInterval
    public var value: Double

    public init(t: TimeInterval, value: Double) {
        self.t = t
        self.value = value
    }
}

public enum DriftUnavailableReason: String, Codable, Sendable, CaseIterable {
    /// Workout shorter than 30 min.
    case workoutTooShort
    /// Fewer than 60 samples for this metric.
    case tooFewSamples
    case noSpeedData
    /// Flag `treadmillDriftAnalysis` is off.
    case treadmillNotSupported
    case metricNotRecorded
    case fitFailed
}

/// Form Drift for one Watch metric over one run: the pace- and grade-adjusted start→finish change.
public struct DriftEstimate: Codable, Sendable, Equatable, Identifiable {
    public var metric: MetricID
    /// `β3 × duration`, canonical unit of the metric. `nil` when unavailable.
    public var drift: Double?
    /// Block-bootstrap 95 % interval (500 resamples, 60 s blocks).
    public var interval95: ValueInterval?
    /// The runner's median drift on similar runs (same kind, duration ±15 %), when ≥ 1 similar run exists.
    public var typicalDrift: Double?
    public var similarRunCount: Int
    public var sampleCount: Int
    public var unavailableReason: DriftUnavailableReason?
    /// True when grade data was available and β2 was fitted.
    public var gradeAdjusted: Bool

    public init(metric: MetricID, drift: Double?, interval95: ValueInterval? = nil, typicalDrift: Double? = nil, similarRunCount: Int = 0,
                sampleCount: Int, unavailableReason: DriftUnavailableReason? = nil, gradeAdjusted: Bool = false) {
        self.metric = metric
        self.drift = drift
        self.interval95 = interval95
        self.typicalDrift = typicalDrift
        self.similarRunCount = similarRunCount
        self.sampleCount = sampleCount
        self.unavailableReason = unavailableReason
        self.gradeAdjusted = gradeAdjusted
    }

    public var id: MetricID { metric }
    public var isAvailable: Bool { drift != nil && unavailableReason == nil }
    /// True when the 95 % interval excludes zero.
    public var isDistinguishableFromZero: Bool {
        guard let interval95 else { return false }
        return !(interval95.lower <= 0 && interval95.upper >= 0)
    }
}

/// Race report only: where pace-adjusted drift began.
public struct DriftChangePoint: Codable, Sendable, Equatable {
    public var metric: MetricID
    public var kilometer: Double
    public var secondsFromStart: TimeInterval

    public init(metric: MetricID, kilometer: Double, secondsFromStart: TimeInterval) {
        self.metric = metric
        self.kilometer = kilometer
        self.secondsFromStart = secondsFromStart
    }
}

public struct DriftReport: Codable, Sendable, Equatable, Identifiable {
    public var workout: WorkoutSummary
    public var estimates: [DriftEstimate]
    public var isRaceReport: Bool
    public var changePoints: [DriftChangePoint]

    public init(workout: WorkoutSummary, estimates: [DriftEstimate], isRaceReport: Bool = false, changePoints: [DriftChangePoint] = []) {
        self.workout = workout
        self.estimates = estimates
        self.isRaceReport = isRaceReport
        self.changePoints = changePoints
    }

    public var id: UUID { workout.id }
    public func estimate(for metric: MetricID) -> DriftEstimate? { estimates.first { $0.metric == metric } }
}
