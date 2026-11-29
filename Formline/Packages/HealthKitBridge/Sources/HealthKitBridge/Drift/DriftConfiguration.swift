import Core
import Foundation

/// The numbers behind Form Drift (spec §4.5, D4). Defaults are the spec's; everything is data so validation
/// work can change it without touching the analysis.
public struct DriftConfiguration: Sendable, Equatable {
    /// "Requires ≥ 30 min": shorter workouts are `.workoutTooShort`.
    public var minimumDurationSeconds: TimeInterval
    /// "… and ≥ 60 samples per metric": fewer usable observations are `.tooFewSamples`.
    public var minimumSamples: Int
    /// "bootstrap 95 % CI (500 resamples …". 0 skips the interval (used for history runs, where only the point
    /// estimate feeds "typical for you").
    public var bootstrapResamples: Int
    /// "… block bootstrap with 60 s blocks)".
    public var blockSeconds: TimeInterval
    /// Level of the reported interval.
    public var confidenceLevel: Double
    /// Cell width of the common time grid (see `SeriesAligner`).
    public var gridSeconds: TimeInterval
    /// Longest gap in speed or grade bridged by interpolation.
    public var maximumGapSeconds: TimeInterval
    /// Centred window speed is averaged over before it enters the model (see `SeriesAligner`).
    public var speedWindowSeconds: TimeInterval
    /// Observations with speed outside this range are left out: below it the runner is walking or standing, and
    /// the straight-line pace adjustment only describes running; above it the speed sample is a glitch.
    public var runningSpeedRange: ClosedRange<Double>
    /// Grade is used only when it is known for at least this share of the observations; otherwise the grade term
    /// is dropped rather than throwing the uncovered observations away.
    public var minimumGradeCoverage: Double
    /// The observations must span at least this share of the workout; `β3 × duration` from less would be an
    /// extrapolation.
    public var minimumTimeCoverage: Double
    /// Huber tuning constant, in robust standard deviations.
    public var huberDelta: Double
    /// Mixed with the workout id and metric to seed the bootstrap, so a workout always gets the same interval.
    public var seed: UInt64

    /// Creates a configuration; every default is the spec's or documented on the property.
    public init(minimumDurationSeconds: TimeInterval = 1800, minimumSamples: Int = 60, bootstrapResamples: Int = 500,
                blockSeconds: TimeInterval = 60, confidenceLevel: Double = 0.95, gridSeconds: TimeInterval = 10,
                maximumGapSeconds: TimeInterval = 60, speedWindowSeconds: TimeInterval = 30,
                runningSpeedRange: ClosedRange<Double> = 1.4...8.0, minimumGradeCoverage: Double = 0.9,
                minimumTimeCoverage: Double = 0.5, huberDelta: Double = 1.345, seed: UInt64 = 0x466F_726D_6C69_6E65) {
        self.minimumDurationSeconds = minimumDurationSeconds
        self.minimumSamples = minimumSamples
        self.bootstrapResamples = bootstrapResamples
        self.blockSeconds = blockSeconds
        self.confidenceLevel = confidenceLevel
        self.gridSeconds = gridSeconds
        self.maximumGapSeconds = maximumGapSeconds
        self.speedWindowSeconds = speedWindowSeconds
        self.runningSpeedRange = runningSpeedRange
        self.minimumGradeCoverage = minimumGradeCoverage
        self.minimumTimeCoverage = minimumTimeCoverage
        self.huberDelta = huberDelta
        self.seed = seed
    }

    /// The aligner these settings describe.
    public var aligner: SeriesAligner {
        SeriesAligner(gridSeconds: gridSeconds, maximumGapSeconds: maximumGapSeconds, speedWindowSeconds: speedWindowSeconds)
    }

    /// The same configuration without the bootstrap: point estimates only.
    public var pointEstimatesOnly: DriftConfiguration {
        var copy = self
        copy.bootstrapResamples = 0
        return copy
    }
}
