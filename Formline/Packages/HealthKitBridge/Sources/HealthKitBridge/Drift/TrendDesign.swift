import Core
import Foundation

/// Why a metric cannot be analysed, with how many usable observations there were.
struct TrendFailure: Error, Equatable {
    var reason: DriftUnavailableReason
    var sampleCount: Int
}

/// The observations of one metric, ready to be regressed on speed, grade and a time term.
///
/// Shared by Form Drift (linear time term), the race report (flat-then-ramp time term) and Fresh-vs-Tired
/// (a tired/fresh indicator), so all three apply the same gates and the same pace and grade adjustment.
struct TrendDesign {
    /// What stands in the last column of the design matrix.
    enum TimeTerm {
        /// `t / duration`: the coefficient is the start→finish change (`β3 × duration`).
        case linear
        /// `max(0, t − onset) / duration`: flat, then a ramp from the onset.
        case hinge(onset: TimeInterval)
        /// 1 from `start` on, 0 before: the coefficient is the level difference.
        case indicator(from: TimeInterval)
    }

    /// Observations in ascending time order.
    let rows: [AlignedRow]
    /// Workout duration in seconds (end − start).
    let duration: TimeInterval
    /// False when speed never varies: its column would duplicate the intercept, so it is left out.
    let usesSpeed: Bool
    /// True when grade is known for the rows and varies; then β2 is fitted.
    let usesGrade: Bool
    /// Mean speed of the rows; the speed column is centred on it.
    let meanSpeed: Double
    /// Mean grade of the rows; the grade column is centred on it.
    let meanGrade: Double

    /// Builds a design from rows that all carry a grade when `gradeAvailable` is true.
    init(rows: [AlignedRow], duration: TimeInterval, gradeAvailable: Bool) {
        self.rows = rows
        self.duration = duration
        let speeds = rows.map(\.speed)
        let grades = gradeAvailable ? rows.compactMap(\.grade) : []
        meanSpeed = Stats.mean(speeds) ?? 0
        meanGrade = Stats.mean(grades) ?? 0
        usesSpeed = Self.varies(speeds)
        usesGrade = gradeAvailable && grades.count == rows.count && Self.varies(grades)
    }

    /// The metric values, one per row.
    var values: [Double] { rows.map(\.value) }
    /// Row times in seconds from workout start.
    var times: [TimeInterval] { rows.map(\.t) }
    /// Index of the speed coefficient, when speed is in the model.
    var speedColumn: Int? { usesSpeed ? 1 : nil }
    /// Index of the grade coefficient, when grade is in the model.
    var gradeColumn: Int? { usesGrade ? (usesSpeed ? 2 : 1) : nil }
    /// Index of the time-term coefficient (always the last column).
    var timeColumn: Int { 1 + (usesSpeed ? 1 : 0) + (usesGrade ? 1 : 0) }

    /// Design matrix rows `[1, speed − mean, grade − mean, time term]` (speed and grade only when used).
    func matrix(_ term: TimeTerm) -> [[Double]] {
        rows.map { row in
            var columns: [Double] = [1]
            columns.reserveCapacity(4)
            if usesSpeed { columns.append(row.speed - meanSpeed) }
            if usesGrade { columns.append((row.grade ?? meanGrade) - meanGrade) }
            switch term {
            case .linear: columns.append(row.t / duration)
            case .hinge(let onset): columns.append(max(0, row.t - onset) / duration)
            case .indicator(let start): columns.append(row.t >= start ? 1 : 0)
            }
            return columns
        }
    }

    /// The metric with the fitted speed and grade effects taken out; level and any change over time stay in.
    func paceAdjustedValues(coefficients: [Double]) -> [Double] {
        let speedEffect = speedColumn.flatMap { $0 < coefficients.count ? coefficients[$0] : nil } ?? 0
        let gradeEffect = gradeColumn.flatMap { $0 < coefficients.count ? coefficients[$0] : nil } ?? 0
        return rows.map { row in
            row.value - speedEffect * (row.speed - meanSpeed) - gradeEffect * ((row.grade ?? meanGrade) - meanGrade)
        }
    }

    /// The same design over a subset of the rows (constant columns are re-detected for the subset).
    func restricted(to keep: (AlignedRow) -> Bool) -> TrendDesign {
        TrendDesign(rows: rows.filter(keep), duration: duration, gradeAvailable: usesGrade)
    }

    /// Median spacing of the rows in seconds; `nil` for fewer than two rows.
    var medianSpacing: TimeInterval? {
        guard rows.count >= 2 else { return nil }
        var gaps: [Double] = []
        gaps.reserveCapacity(rows.count - 1)
        for index in 1..<rows.count { gaps.append(rows[index].t - rows[index - 1].t) }
        return Stats.median(gaps)
    }

    /// A column that is constant (to rounding) cannot sit next to the intercept: Core's solver would call the
    /// design rank-deficient.
    private static func varies(_ values: [Double]) -> Bool {
        guard let low = values.min(), let high = values.max() else { return false }
        return high - low > 1e-9 * max(1, abs(low), abs(high))
    }
}

extension TrendDesign {
    /// Applies the spec's gates and aligns the series (spec §4.5: "Requires ≥ 30 min and ≥ 60 samples per
    /// metric"; treadmill workouts need flag `treadmillDriftAnalysis`).
    static func prepare(metric: MetricID, workout: WorkoutSummary, series: WorkoutSeries, configuration: DriftConfiguration,
                        flags: FeatureFlags) -> Result<TrendDesign, TrendFailure> {
        if workout.kind == .treadmillRun, !flags.isEnabled(.treadmillDriftAnalysis) {
            return .failure(TrendFailure(reason: .treadmillNotSupported, sampleCount: 0))
        }
        let duration = workout.durationSeconds
        guard duration.isFinite, duration >= configuration.minimumDurationSeconds, duration > 0 else {
            return .failure(TrendFailure(reason: .workoutTooShort, sampleCount: 0))
        }
        let metricSamples = series.samples(for: metric).filter { $0.t.isFinite && $0.value.isFinite && $0.t >= 0 && $0.t <= duration }
        guard !metricSamples.isEmpty else { return .failure(TrendFailure(reason: .metricNotRecorded, sampleCount: 0)) }
        guard !series.speed.isEmpty else { return .failure(TrendFailure(reason: .noSpeedData, sampleCount: 0)) }

        let aligner = SeriesAligner(gridSeconds: configuration.gridSeconds, maximumGapSeconds: configuration.maximumGapSeconds)
        let aligned = aligner.align(metric: metricSamples, speed: series.speed, grade: series.grade)
        guard !aligned.isEmpty else { return .failure(TrendFailure(reason: .noSpeedData, sampleCount: 0)) }
        var rows = aligned.filter { configuration.runningSpeedRange.contains($0.speed) }

        // Grade: use it when the route covers (almost) every observation, and then only those observations.
        let withGrade = rows.filter { $0.grade != nil }
        let gradeAvailable = !rows.isEmpty && Double(withGrade.count) >= configuration.minimumGradeCoverage * Double(rows.count)
        if gradeAvailable { rows = withGrade }

        guard rows.count >= configuration.minimumSamples, let first = rows.first, let last = rows.last else {
            return .failure(TrendFailure(reason: .tooFewSamples, sampleCount: rows.count))
        }
        guard last.t - first.t >= configuration.minimumTimeCoverage * duration else {
            return .failure(TrendFailure(reason: .tooFewSamples, sampleCount: rows.count))
        }
        return .success(TrendDesign(rows: rows, duration: duration, gradeAvailable: gradeAvailable))
    }
}
