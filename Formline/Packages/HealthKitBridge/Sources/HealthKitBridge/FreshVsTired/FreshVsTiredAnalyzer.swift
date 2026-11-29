import Core
import Foundation

/// Fresh-vs-Tired: the first part of a run against the last part, per Watch metric, at the same pace.
///
/// The observations of the two windows are fitted together with the robust model
/// `m = β0 + β1·speed + β2·grade + δ·tired`, where `tired` is 0 in the fresh window and 1 in the tired one.
/// `δ` is the pace- (and grade-) adjusted difference; it gets a block-bootstrap 95 % interval like Form Drift.
/// When the runner's pace in the two windows does not overlap, pace and tiredness cannot be told apart and the
/// interval says so by being wide.
///
/// The same gates as Form Drift apply (≥ 30 min, enough samples, speed data, the treadmill flag), plus a
/// minimum number of observations in each window.
public struct FreshVsTiredAnalyzer: Sendable {
    /// Window settings.
    public let configuration: FreshVsTiredConfiguration
    /// The Form Drift settings (gates, alignment, bootstrap) shared with `DriftAnalyzer`.
    public let drift: DriftConfiguration
    /// Feature-flag snapshot (only `treadmillDriftAnalysis` is read).
    public let flags: FeatureFlags

    /// Creates an analyzer.
    public init(configuration: FreshVsTiredConfiguration = FreshVsTiredConfiguration(), drift: DriftConfiguration = DriftConfiguration(),
                flags: FeatureFlags = .defaults) {
        self.configuration = configuration
        self.drift = drift
        self.flags = flags
    }

    /// The two windows for a workout, in seconds from its start.
    public func windows(for workout: WorkoutSummary) -> (fresh: ClosedRange<TimeInterval>, tired: ClosedRange<TimeInterval>) {
        let duration = max(0, workout.durationSeconds)
        let fraction = min(0.5, max(0, configuration.windowFraction))
        let freshEnd = fraction * duration
        let freshStart = min(max(0, configuration.leadInSeconds), freshEnd)
        return (freshStart...freshEnd, ((1 - fraction) * duration)...duration)
    }

    /// Fresh against tired for one metric. Never fails: without enough data the comparison says why.
    public func compare(metric: MetricID, workout: WorkoutSummary, series: WorkoutSeries) -> FreshVsTiredComparison {
        let whole: TrendDesign
        switch TrendDesign.prepare(metric: metric, workout: workout, series: series, configuration: drift, flags: flags) {
        case .failure(let failure):
            return FreshVsTiredComparison(metric: metric, unavailableReason: failure.reason)
        case .success(let prepared):
            whole = prepared
        }
        let windows = windows(for: workout)
        let tiredStart = windows.tired.lowerBound
        let design = whole.restricted { ($0.t >= windows.fresh.lowerBound && $0.t < windows.fresh.upperBound) || $0.t >= tiredStart }
        let tiredCount = design.rows.filter { $0.t >= tiredStart }.count
        let freshCount = design.rows.count - tiredCount
        var comparison = FreshVsTiredComparison(metric: metric, freshSampleCount: freshCount, tiredSampleCount: tiredCount)
        guard freshCount >= configuration.minimumSamplesPerWindow, tiredCount >= configuration.minimumSamplesPerWindow else {
            comparison.unavailableReason = .tooFewSamples
            return comparison
        }
        let x = design.matrix(.indicator(from: tiredStart))
        let y = design.values
        let column = design.timeColumn
        guard let fit = Regression.huber(x: x, y: y, delta: drift.huberDelta), column < fit.coefficients.count,
              fit.coefficients[column].isFinite, fit.coefficients[0].isFinite,
              let referenceSpeed = Stats.median(design.rows.map(\.speed)) else {
            comparison.unavailableReason = .fitFailed
            return comparison
        }
        // Speed and grade are centred on their means, so the intercept is the fresh level at the mean speed
        // and grade; move it to the reference (median) speed.
        let speedEffect = design.speedColumn.map { fit.coefficients[$0] } ?? 0
        let fresh = fit.coefficients[0] + speedEffect * (referenceSpeed - design.meanSpeed)
        let difference = fit.coefficients[column]
        let blockLength = TrendBootstrap.blockLength(blockSeconds: drift.blockSeconds, medianSpacing: design.medianSpacing)
        let seed = TrendBootstrap.seed(workoutID: workout.id, metric: metric, purpose: 2, base: drift.seed)
        comparison.freshValue = fresh
        comparison.tiredValue = fresh + difference
        comparison.difference = difference
        comparison.referenceSpeed = referenceSpeed
        comparison.gradeAdjusted = design.usesGrade
        comparison.interval95 = TrendBootstrap.interval(x: x, y: y, coefficient: column, blockLength: blockLength,
                                                        resamples: drift.bootstrapResamples, level: drift.confidenceLevel,
                                                        delta: drift.huberDelta, seed: seed)
        return comparison
    }

    /// Fresh against tired for every metric in `metrics`, in that order.
    public func report(workout: WorkoutSummary, series: WorkoutSeries, metrics: [MetricID] = DriftAnalyzer.driftMetrics) -> FreshVsTiredReport {
        let windows = windows(for: workout)
        return FreshVsTiredReport(workout: workout, freshStartSeconds: windows.fresh.lowerBound, freshEndSeconds: windows.fresh.upperBound,
                                  tiredStartSeconds: windows.tired.lowerBound,
                                  comparisons: metrics.map { compare(metric: $0, workout: workout, series: series) })
    }
}
