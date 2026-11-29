import Core
import Foundation

/// The known truth behind one synthetic Watch metric:
/// `m(t) = intercept + speedCoefficient·speed(t) + gradeCoefficient·grade(t) + drift·t/duration + noise`.
///
/// With a planted onset (`SyntheticWorkoutConfig.driftOnsetKilometer`) the time term is zero until the onset
/// and then rises in a straight line to `drift` at the finish.
public struct WatchMetricModel: Sendable, Equatable {
    /// β0: the value at speed 0, grade 0 and time 0, canonical unit of the metric.
    public var intercept: Double
    /// β1: change per 1 m/s of speed.
    public var speedCoefficient: Double
    /// β2: change per unit of grade (1.0 = a 100 % slope, so a 3 % hill adds `0.03 × gradeCoefficient`).
    public var gradeCoefficient: Double
    /// The planted start→finish change at constant pace and grade (`β3 × duration`).
    public var drift: Double
    /// Standard deviation of the sample noise.
    public var noise: Double
    /// Lag-1 autocorrelation of the noise between consecutive samples, `0 ..< 1` (0 = independent samples).
    public var noiseCorrelation: Double
    /// Gross errors added on top of the noise; `nil` for none.
    public var outliers: OutlierModel?
    /// Stretches with no samples at all; `nil` for none.
    public var missing: MissingModel?
    /// False when the Watch did not record this metric (older Watch, indoor run): the series is empty.
    public var isRecorded: Bool

    /// Creates a model from its regression coefficients.
    public init(intercept: Double, speedCoefficient: Double, gradeCoefficient: Double = 0, drift: Double = 0, noise: Double,
                noiseCorrelation: Double = 0, outliers: OutlierModel? = nil, missing: MissingModel? = nil, isRecorded: Bool = true) {
        self.intercept = intercept
        self.speedCoefficient = speedCoefficient
        self.gradeCoefficient = gradeCoefficient
        self.drift = drift
        self.noise = noise
        self.noiseCorrelation = noiseCorrelation
        self.outliers = outliers
        self.missing = missing
        self.isRecorded = isRecorded
    }

    /// Creates a model from the value seen at a reference speed on level ground, which is easier to read than β0.
    public init(value: Double, atSpeed referenceSpeed: Double, speedCoefficient: Double, gradeCoefficient: Double = 0,
                drift: Double = 0, noise: Double) {
        self.init(intercept: value - speedCoefficient * referenceSpeed, speedCoefficient: speedCoefficient,
                  gradeCoefficient: gradeCoefficient, drift: drift, noise: noise)
    }

    /// Noise-free, drift-free value at a speed and grade.
    public func baseline(speed: Double, grade: Double) -> Double {
        intercept + speedCoefficient * speed + gradeCoefficient * grade
    }

    /// A plausible recreational-to-club runner for each drift metric (W1–W4, W5 power, W6), with zero drift.
    /// Reference point: 3.3 m/s (about 5:03 /km) on level ground.
    public static func typical(for metric: MetricID) -> WatchMetricModel? {
        switch metric {
        case .watchCadence: WatchMetricModel(value: 170, atSpeed: 3.3, speedCoefficient: 8, gradeCoefficient: 30, noise: 2)
        case .watchGroundContactTime: WatchMetricModel(value: 250, atSpeed: 3.3, speedCoefficient: -36, gradeCoefficient: 100, noise: 6)
        case .watchVerticalOscillation: WatchMetricModel(value: 8.6, atSpeed: 3.3, speedCoefficient: -0.3, gradeCoefficient: -6, noise: 0.4)
        case .watchStrideLength: WatchMetricModel(value: 116, atSpeed: 3.3, speedCoefficient: 30, gradeCoefficient: -120, noise: 3)
        case .watchPower: WatchMetricModel(value: 235, atSpeed: 3.3, speedCoefficient: 70, gradeCoefficient: 1500, noise: 12)
        case .watchHeartRate: WatchMetricModel(value: 148, atSpeed: 3.3, speedCoefficient: 24, gradeCoefficient: 300, noise: 2)
        default: nil
        }
    }

    /// `typical(for:)` for every drift metric.
    public static var typicalRunner: [MetricID: WatchMetricModel] {
        var models: [MetricID: WatchMetricModel] = [:]
        for metric in SyntheticWorkoutConfig.modelledMetrics {
            models[metric] = typical(for: metric)
        }
        return models
    }
}

/// Gross errors: with probability `rate`, a sample inside `window` gets `magnitude` added.
public struct OutlierModel: Sendable, Equatable {
    /// Probability that a sample inside the window is an outlier, `0 ... 1`.
    public var rate: Double
    /// What an outlier adds, in the metric's unit. Signed: positive outliers read too high.
    public var magnitude: Double
    /// Part of the workout where outliers can occur, as fractions of its duration (`0 ... 1` = anywhere).
    /// One-signed outliers late in a run are what fools an ordinary least-squares trend.
    public var window: ClosedRange<Double>
    /// When true each outlier's sign is random, otherwise all share the sign of `magnitude`.
    public var randomSign: Bool

    /// Creates an outlier model.
    public init(rate: Double, magnitude: Double, window: ClosedRange<Double> = 0...1, randomSign: Bool = false) {
        self.rate = rate
        self.magnitude = magnitude
        self.window = window
        self.randomSign = randomSign
    }
}

/// Stretches with no samples (the Watch lost the metric for a while). Placed at seeded random times away from
/// the first and last tenth of the workout.
public struct MissingModel: Sendable, Equatable {
    /// How many stretches.
    public var stretchCount: Int
    /// Length of each stretch, seconds.
    public var stretchSeconds: TimeInterval

    /// Creates a missing-data model.
    public init(stretchCount: Int, stretchSeconds: TimeInterval) {
        self.stretchCount = stretchCount
        self.stretchSeconds = stretchSeconds
    }
}
