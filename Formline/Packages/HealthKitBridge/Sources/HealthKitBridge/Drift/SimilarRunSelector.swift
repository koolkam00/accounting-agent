import Core
import Foundation

/// "Compare against the runner's median drift on similar runs (same workout type, duration ±15 %)" (spec §4.5).
public struct SimilarRunSelector: Sendable, Equatable {
    /// Allowed relative difference in duration: 0.15 = within ±15 % of the run being reported.
    public var durationTolerance: Double
    /// Only runs that started within this many days before the run being reported count; `nil` = no limit.
    public var lookbackDays: Double?
    /// At most this many runs are used, the most recent first.
    public var maximumRuns: Int

    /// Creates a selector. Defaults: ±15 %, the 180 days before the run, at most 12 runs.
    public init(durationTolerance: Double = 0.15, lookbackDays: Double? = 180, maximumRuns: Int = 12) {
        self.durationTolerance = durationTolerance
        self.lookbackDays = lookbackDays
        self.maximumRuns = maximumRuns
    }

    /// True when `candidate` counts as similar to `workout`: another workout of the same `WorkoutKind`, started
    /// earlier (inside the look-back window), whose duration is within ±15 % of `workout`'s.
    ///
    /// Only EARLIER runs count, so "typical for you" describes what was typical when the run happened and a
    /// run's report does not change every time a later run is recorded.
    public func isSimilar(_ candidate: WorkoutSummary, to workout: WorkoutSummary) -> Bool {
        guard candidate.id != workout.id, candidate.kind == workout.kind, candidate.start < workout.start else { return false }
        if let lookbackDays, workout.start.timeIntervalSince(candidate.start) > lookbackDays * 86_400 { return false }
        let duration = workout.durationSeconds
        guard duration > 0, candidate.durationSeconds > 0 else { return false }
        // The small allowance keeps a run at exactly ±15 % inside despite floating-point rounding.
        return abs(candidate.durationSeconds - duration) <= durationTolerance * duration * (1 + 1e-12)
    }

    /// The similar runs in `history`, most recent first, at most `maximumRuns` (duplicates by id are ignored).
    public func similarRuns(to workout: WorkoutSummary, in history: [WorkoutSummary]) -> [WorkoutSummary] {
        var seen = Set<UUID>()
        let similar = history
            .filter { isSimilar($0, to: workout) && seen.insert($0.id).inserted }
            .sorted { ($0.start, $0.id.uuidString) > ($1.start, $1.id.uuidString) }
        return Array(similar.prefix(max(0, maximumRuns)))
    }

    /// The runner's typical drift for a metric: the median of the drifts that the similar runs' reports could
    /// measure, and how many runs that is. `nil` when none of them has a drift for the metric.
    public func typicalDrift(for metric: MetricID, in similarReports: [DriftReport]) -> (median: Double, runCount: Int)? {
        let drifts = similarReports.compactMap { report -> Double? in
            guard let estimate = report.estimate(for: metric), estimate.isAvailable else { return nil }
            return estimate.drift
        }
        guard let median = Stats.median(drifts) else { return nil }
        return (median, drifts.count)
    }

    /// `report` with `typicalDrift` and `similarRunCount` filled in for every metric it could measure, from the
    /// reports of its similar runs. Reports of runs that are not similar to it are ignored.
    public func applyingTypicalDrift(to report: DriftReport, history: [DriftReport]) -> DriftReport {
        let similarIDs = Set(similarRuns(to: report.workout, in: history.map(\.workout)).map(\.id))
        let similarReports = history.filter { similarIDs.contains($0.workout.id) }
        var updated = report
        updated.estimates = report.estimates.map { estimate in
            var copy = estimate
            if estimate.isAvailable, let typical = typicalDrift(for: estimate.metric, in: similarReports) {
                copy.typicalDrift = typical.median
                copy.similarRunCount = typical.runCount
            } else {
                copy.typicalDrift = nil
                copy.similarRunCount = 0
            }
            return copy
        }
        return updated
    }
}
