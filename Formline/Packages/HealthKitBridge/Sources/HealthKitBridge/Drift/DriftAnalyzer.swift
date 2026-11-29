import Core
import Foundation

/// Form Drift (spec §4.5, D4): how much a Watch metric changed from the start of a run to the finish once pace
/// and hills are accounted for.
///
/// For each metric `m` it fits the robust (Huber) linear model
/// `m(t) = β0 + β1·speed(t) + β2·grade(t) + β3·t` with Core's `Regression.huber` and reports
/// `drift = β3 × duration` with a block-bootstrap 95 % interval (500 resamples, 60 s blocks, seeded).
///
/// - The grade term is dropped, and `gradeAdjusted` is false, when the workout has no route.
/// - "Requires ≥ 30 min and ≥ 60 samples per metric": otherwise the estimate carries an `unavailableReason`
///   and no number.
/// - Treadmill workouts are `.treadmillNotSupported` unless flag `treadmillDriftAnalysis` is on.
///
/// Pure and deterministic: the same workout and series always give the same estimate and interval.
public struct DriftAnalyzer: Sendable {
    /// Bump when a change here can alter a reported number; cached reports from other versions are stale.
    public static let algorithmVersion = 1

    /// The metrics Form Drift is reported for: W1 cadence, W2 contact time, W3 bounce, W4 stride length,
    /// W5 power and W6 heart rate. (W5 speed is what the others are adjusted for.)
    public static let driftMetrics: [MetricID] = [
        .watchCadence, .watchGroundContactTime, .watchVerticalOscillation, .watchStrideLength, .watchPower, .watchHeartRate,
    ]

    /// The thresholds and bootstrap settings in use.
    public let configuration: DriftConfiguration
    /// Feature-flag snapshot (only `treadmillDriftAnalysis` is read).
    public let flags: FeatureFlags

    /// Creates an analyzer.
    public init(configuration: DriftConfiguration = DriftConfiguration(), flags: FeatureFlags = .defaults) {
        self.configuration = configuration
        self.flags = flags
    }

    /// Drift of one metric over one workout. Never fails: when the data cannot support a number the estimate
    /// has `drift == nil` and says why in `unavailableReason`.
    public func estimate(for metric: MetricID, workout: WorkoutSummary, series: WorkoutSeries) -> DriftEstimate {
        let design: TrendDesign
        switch TrendDesign.prepare(metric: metric, workout: workout, series: series, configuration: configuration, flags: flags) {
        case .failure(let failure):
            return DriftEstimate(metric: metric, drift: nil, sampleCount: failure.sampleCount, unavailableReason: failure.reason)
        case .success(let prepared):
            design = prepared
        }
        let x = design.matrix(.linear)
        let y = design.values
        let column = design.timeColumn
        // The time column is t ÷ duration, so its coefficient is β3 × duration: the drift itself.
        guard let fit = Regression.huber(x: x, y: y, delta: configuration.huberDelta), column < fit.coefficients.count,
              fit.coefficients[column].isFinite else {
            return DriftEstimate(metric: metric, drift: nil, sampleCount: design.rows.count, unavailableReason: .fitFailed)
        }
        let blockLength = TrendBootstrap.blockLength(blockSeconds: configuration.blockSeconds, medianSpacing: design.medianSpacing)
        let seed = TrendBootstrap.seed(workoutID: workout.id, metric: metric, purpose: 1, base: configuration.seed)
        let interval = TrendBootstrap.interval(x: x, y: y, coefficient: column, blockLength: blockLength,
                                               resamples: configuration.bootstrapResamples, level: configuration.confidenceLevel,
                                               delta: configuration.huberDelta, seed: seed)
        return DriftEstimate(metric: metric, drift: fit.coefficients[column], interval95: interval, sampleCount: design.rows.count,
                             gradeAdjusted: design.usesGrade)
    }

    /// Drift of every metric in `metrics`, in that order.
    public func estimates(workout: WorkoutSummary, series: WorkoutSeries, metrics: [MetricID] = DriftAnalyzer.driftMetrics) -> [DriftEstimate] {
        metrics.map { estimate(for: $0, workout: workout, series: series) }
    }

    /// A drift report with estimates only: no "typical for you" (see `SimilarRunSelector`) and no change
    /// points (see `RaceReportBuilder`).
    public func report(workout: WorkoutSummary, series: WorkoutSeries) -> DriftReport {
        DriftReport(workout: workout, estimates: estimates(workout: workout, series: series))
    }
}
