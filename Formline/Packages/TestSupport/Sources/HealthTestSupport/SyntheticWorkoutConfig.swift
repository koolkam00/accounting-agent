import Core
import Foundation

/// How long a synthetic workout lasts.
public enum WorkoutLength: Sendable, Equatable {
    /// Run for this many seconds (rounded to whole seconds).
    case duration(TimeInterval)
    /// Run until this many metres are covered; the duration follows from the pace.
    case distance(Double)
}

/// Everything that defines one synthetic running workout. The same configuration always generates the same workout.
public struct SyntheticWorkoutConfig: Sendable, Equatable {
    /// The Watch metrics the generator models with a planted trend: W1 cadence, W2 contact time, W3 bounce,
    /// W4 stride length, W5 power and W6 heart rate. (W5 speed is the regressor and comes from the speed profile.)
    public static let modelledMetrics: [MetricID] = [
        .watchCadence, .watchGroundContactTime, .watchVerticalOscillation, .watchStrideLength, .watchPower, .watchHeartRate,
    ]

    /// Seed of every random draw.
    public var seed: UInt64
    /// Workout id; `nil` derives one from the seed.
    public var id: UUID?
    /// When the workout started.
    public var start: Date
    /// Outdoor run, treadmill run or race.
    public var kind: WorkoutKind
    /// Duration or distance.
    public var length: WorkoutLength
    /// Intended pace over the workout.
    public var speedProfile: SpeedProfile
    /// Hills, level ground, or no route at all.
    public var terrain: Terrain
    /// How much hills slow the runner: speed is multiplied by `1 − sensitivity × grade` (3 → a 3 % climb costs 9 %).
    public var gradeSpeedSensitivity: Double
    /// Standard deviation of the slow, natural wander of the true speed, m/s.
    public var speedWander: Double
    /// Standard deviation of the noise on each reported speed sample, m/s.
    public var speedMeasurementNoise: Double
    /// Seconds between samples of every metric and of speed.
    public var sampleInterval: TimeInterval
    /// Seconds between grade samples.
    public var gradeSampleInterval: TimeInterval
    /// Standard deviation of the noise on each grade sample (fraction).
    public var gradeNoise: Double
    /// Each step-count sample covers a whole number of seconds drawn uniformly from this range.
    public var stepSampleSeconds: ClosedRange<Int>
    /// Truth for each modelled metric. A metric that is absent is not recorded.
    public var metrics: [MetricID: WatchMetricModel]
    /// Race reports: the kilometre at which every metric's drift begins. `nil` = drift grows from the first second.
    public var driftOnsetKilometer: Double?
    /// Shoe the workout is tagged with.
    public var shoeID: UUID?

    /// Creates a configuration. Defaults: a level outdoor route, samples every 5 s, a typical runner, no drift.
    public init(seed: UInt64, id: UUID? = nil, start: Date = Date(timeIntervalSince1970: 1_767_225_600), kind: WorkoutKind = .outdoorRun,
                length: WorkoutLength, speedProfile: SpeedProfile, terrain: Terrain = .flat, gradeSpeedSensitivity: Double = 3,
                speedWander: Double = 0.05, speedMeasurementNoise: Double = 0.03, sampleInterval: TimeInterval = 5,
                gradeSampleInterval: TimeInterval = 10, gradeNoise: Double = 0.002, stepSampleSeconds: ClosedRange<Int> = 5...15,
                metrics: [MetricID: WatchMetricModel] = WatchMetricModel.typicalRunner, driftOnsetKilometer: Double? = nil, shoeID: UUID? = nil) {
        self.seed = seed
        self.id = id
        self.start = start
        self.kind = kind
        self.length = length
        self.speedProfile = speedProfile
        self.terrain = terrain
        self.gradeSpeedSensitivity = gradeSpeedSensitivity
        self.speedWander = speedWander
        self.speedMeasurementNoise = speedMeasurementNoise
        self.sampleInterval = sampleInterval
        self.gradeSampleInterval = gradeSampleInterval
        self.gradeNoise = gradeNoise
        self.stepSampleSeconds = stepSampleSeconds
        self.metrics = metrics
        self.driftOnsetKilometer = driftOnsetKilometer
        self.shoeID = shoeID
    }

    /// Sets the planted start→finish drift of one metric (no-op for a metric that is not modelled).
    public mutating func setDrift(_ drift: Double, for metric: MetricID) {
        metrics[metric]?.drift = drift
    }

    /// A copy with the planted drifts replaced.
    public func withDrift(_ drifts: [MetricID: Double]) -> SyntheticWorkoutConfig {
        var copy = self
        for (metric, drift) in drifts { copy.setDrift(drift, for: metric) }
        return copy
    }

    /// Applies a change to every modelled metric (e.g. to scale the noise or add outliers everywhere).
    public mutating func updateEveryMetric(_ change: (MetricID, inout WatchMetricModel) -> Void) {
        for metric in Self.modelledMetrics {
            guard var model = metrics[metric] else { continue }
            change(metric, &model)
            metrics[metric] = model
        }
    }
}

// MARK: - Presets

extension SyntheticWorkoutConfig {
    /// An even-paced run on level ground.
    public static func steady(minutes: Double = 40, speed: Double = 3.3, seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        SyntheticWorkoutConfig(seed: seed, length: .duration(minutes * 60), speedProfile: .steady(metersPerSecond: speed))
    }

    /// A run that gets steadily faster (or slower) from the first second to the last.
    public static func progressive(minutes: Double = 45, from start: Double = 3.0, to end: Double = 3.8, seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        SyntheticWorkoutConfig(seed: seed, length: .duration(minutes * 60), speedProfile: .progressive(start: start, end: end))
    }

    /// Warm-up, fast repeats with recoveries, easy running to the end.
    public static func intervals(minutes: Double = 50, session: IntervalSession = IntervalSession(), seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        SyntheticWorkoutConfig(seed: seed, length: .duration(minutes * 60), speedProfile: .intervals(session))
    }

    /// An even-effort run over rolling hills (grade within about ±`amplitude`).
    public static func hilly(minutes: Double = 45, speed: Double = 3.3, amplitude: Double = 0.04, wavelengthMeters: Double = 900,
                             seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        SyntheticWorkoutConfig(seed: seed, length: .duration(minutes * 60), speedProfile: .steady(metersPerSecond: speed),
                               terrain: .rolling(amplitude: amplitude, wavelengthMeters: wavelengthMeters))
    }

    /// An indoor run: no route, and (by default) no contact time, bounce or stride length, whose availability on
    /// treadmills is an open question.
    public static func treadmill(minutes: Double = 35, speed: Double = 3.2, recordsRunningDynamics: Bool = false,
                                 seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        var config = SyntheticWorkoutConfig(seed: seed, kind: .treadmillRun, length: .duration(minutes * 60),
                                            speedProfile: .steady(metersPerSecond: speed), terrain: .noRoute)
        if !recordsRunningDynamics {
            for metric in [MetricID.watchGroundContactTime, .watchVerticalOscillation, .watchStrideLength] {
                config.metrics[metric]?.isRecorded = false
            }
        }
        return config
    }

    /// What a Watch typically records for a half marathon: 21.2 km. GPS tracks run a little long (nobody runs
    /// the measured line), and Core's race-report rule is "≥ 21.1 km", which an exact 21.0975 km would miss.
    public static let recordedHalfMarathonMeters = 21_200.0

    /// A race over a fixed distance at an even pace. With `driftOnsetKilometer` every planted drift is zero until
    /// that kilometre and then grows in a straight line to its full value at the finish.
    public static func race(distanceMeters: Double = recordedHalfMarathonMeters, speed: Double = 3.9,
                            driftOnsetKilometer: Double? = nil, seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        SyntheticWorkoutConfig(seed: seed, kind: .race, length: .distance(distanceMeters), speedProfile: .steady(metersPerSecond: speed),
                               driftOnsetKilometer: driftOnsetKilometer)
    }

    /// A half marathon as recorded (21.2 km).
    public static func halfMarathon(speed: Double = 3.9, driftOnsetKilometer: Double? = nil, seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        race(distanceMeters: recordedHalfMarathonMeters, speed: speed, driftOnsetKilometer: driftOnsetKilometer, seed: seed)
    }

    /// A marathon as recorded (42.4 km).
    public static func marathon(speed: Double = 3.6, driftOnsetKilometer: Double? = nil, seed: UInt64 = 1) -> SyntheticWorkoutConfig {
        race(distanceMeters: 2 * recordedHalfMarathonMeters, speed: speed, driftOnsetKilometer: driftOnsetKilometer, seed: seed)
    }
}
