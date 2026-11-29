import Core
import Foundation

/// Race report (spec §4.5): "for workouts ≥ 21.1 km, add a change-point … on the pace-adjusted residuals
/// giving the km where drift began".
///
/// For each metric the builder
/// 1. fits the Form Drift model robustly and removes the fitted pace and grade effects, leaving the level and
///    whatever changes over time;
/// 2. summarises that series as one median per minute;
/// 3. searches for the onset of "flat, then drifting" with Core's `ChangePoint.hingeOnset`, then re-fits pace
///    and grade with that break in the model and searches again;
/// 4. reports the onset ONLY when the break is supported by the data: the flat-then-drift shape must fit
///    clearly better than both "no drift" and "steady drift from the start" (see `RaceReportConfiguration`).
///    Otherwise it reports nothing — a change point that is not there is worse than a missed one.
///
/// The spec offers "PELT or binary segmentation"; those find jumps in the mean, and on a series that is flat and
/// then ramps they put the break in the middle of the ramp. The hinge search finds where the ramp starts,
/// which is what "the km where drift began" asks for.
public struct RaceReportBuilder: Sendable {
    /// Change-point settings.
    public let configuration: RaceReportConfiguration
    /// The Form Drift settings (gates, alignment) shared with `DriftAnalyzer`.
    public let drift: DriftConfiguration
    /// Feature-flag snapshot (only `treadmillDriftAnalysis` is read).
    public let flags: FeatureFlags

    /// Creates a builder.
    public init(configuration: RaceReportConfiguration = RaceReportConfiguration(), drift: DriftConfiguration = DriftConfiguration(),
                flags: FeatureFlags = .defaults) {
        self.configuration = configuration
        self.drift = drift
        self.flags = flags
    }

    /// True when the workout gets a race report: `WorkoutSummary.qualifiesForRaceReport` (≥ 21.1 km), or — when
    /// the workout carries no distance — at least that far by its speed samples.
    public func qualifies(_ workout: WorkoutSummary, series: WorkoutSeries) -> Bool {
        if workout.distanceMeters != nil { return workout.qualifiesForRaceReport }
        guard let timeline = DistanceTimeline(speed: series.speed, duration: workout.durationSeconds, totalMeters: nil) else { return false }
        var measured = workout
        measured.distanceMeters = timeline.totalMeters
        return measured.qualifiesForRaceReport
    }

    /// `report` as a race report — `isRaceReport` set and a change point for every metric whose drift has a
    /// supported onset — when the workout qualifies; otherwise `report` unchanged.
    public func raceReport(from report: DriftReport, series: WorkoutSeries) -> DriftReport {
        guard qualifies(report.workout, series: series) else { return report }
        var race = report
        race.isRaceReport = true
        race.changePoints = report.estimates.filter(\.isAvailable).compactMap {
            changePoint(for: $0.metric, workout: report.workout, series: series)
        }
        return race
    }

    /// Where the metric's pace-adjusted drift began, or `nil` when no break is supported by the data (including
    /// when the metric cannot be analysed at all).
    public func changePoint(for metric: MetricID, workout: WorkoutSummary, series: WorkoutSeries) -> DriftChangePoint? {
        guard case .success(let design) = TrendDesign.prepare(metric: metric, workout: workout, series: series,
                                                             configuration: drift, flags: flags),
              let timeline = DistanceTimeline(speed: series.speed, duration: workout.durationSeconds, totalMeters: workout.distanceMeters),
              let hinge = onset(in: design), isSupported(hinge),
              let kilometer = timeline.kilometers(at: hinge.breakpoint) else { return nil }
        return DriftChangePoint(metric: metric, kilometer: kilometer, secondsFromStart: hinge.breakpoint)
    }

    // MARK: - Search

    /// The best flat-then-ramp description of the pace-adjusted series, or `nil` when there is too little to search.
    func onset(in design: TrendDesign) -> HingeFit? {
        let values = design.values
        guard var fit = Regression.huber(x: design.matrix(.linear), y: values, delta: drift.huberDelta) else { return nil }
        var best: HingeFit?
        for pass in 0...max(0, configuration.refinementPasses) {
            let bins = binnedMedians(times: design.times, values: design.paceAdjustedValues(coefficients: fit.coefficients))
            let edge = max(configuration.minimumEdgeBins, Int((configuration.edgeFraction * Double(bins.times.count)).rounded(.up)))
            guard let hinge = ChangePoint.hingeOnset(x: bins.times, y: bins.values, minSegment: edge) else { return best }
            let settled = best?.breakIndex == hinge.breakIndex
            best = hinge
            if settled || pass == configuration.refinementPasses { break }
            // Re-estimate the pace and grade effects with the break in the model, so a late drift is not
            // partly explained away as a pace effect (or the other way round).
            guard let refit = Regression.huber(x: design.matrix(.hinge(onset: hinge.breakpoint)), y: values, delta: drift.huberDelta) else { break }
            fit = refit
        }
        return best
    }

    /// "Report none when no break is supported by the data."
    func isSupported(_ hinge: HingeFit) -> Bool {
        let degreesOfFreedom = Double(hinge.sampleCount - 3)
        guard degreesOfFreedom > 0, hinge.constantSSE > 0 else { return false }
        let gainOverFlat = hinge.constantSSE - hinge.hingeSSE
        let gainOverLine = hinge.lineSSE - hinge.hingeSSE
        guard gainOverFlat > 0, gainOverLine > 0 else { return false }
        let noise = hinge.hingeSSE / degreesOfFreedom
        // A perfect fit (noise-free data) with a real gain over both simpler shapes is a break.
        guard noise > 0 else { return gainOverLine > 1e-9 * hinge.constantSSE }
        return gainOverFlat / 2 / noise > configuration.breakVersusFlatThreshold
            && gainOverLine / noise > configuration.breakVersusLineThreshold
    }

    /// One median per time bin (bins with too few observations are skipped); `times` are the bin centres.
    func binnedMedians(times: [TimeInterval], values: [Double]) -> (times: [TimeInterval], values: [Double]) {
        guard configuration.binSeconds > 0, times.count == values.count else { return ([], []) }
        var bins: [Int: [Double]] = [:]
        for (time, value) in zip(times, values) where time.isFinite && value.isFinite && time >= 0 {
            bins[Int((time / configuration.binSeconds).rounded(.down)), default: []].append(value)
        }
        var binTimes: [TimeInterval] = []
        var binValues: [Double] = []
        for index in bins.keys.sorted() {
            guard let members = bins[index], members.count >= configuration.minimumBinSamples, let median = Stats.median(members) else { continue }
            binTimes.append((Double(index) + 0.5) * configuration.binSeconds)
            binValues.append(median)
        }
        return (binTimes, binValues)
    }
}
