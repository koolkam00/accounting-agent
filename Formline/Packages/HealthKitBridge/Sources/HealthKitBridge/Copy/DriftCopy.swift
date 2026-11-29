import Core
import Foundation

/// Display strings for Form Drift, race reports and Fresh-vs-Tired, in the spec's style:
/// "Contact time +14 ms by the end, pace-adjusted (typical for you: +6 ms)".
///
/// Strings only — no SwiftUI. Every sentence describes; none explains why, judges, or advises. When the interval
/// includes zero the copy says there is no clear change instead of leading with a number, and when data is
/// missing it says what is missing. All of it passes `CopySafety` (tested).
public struct DriftCopy: Sendable, Equatable {
    /// Units for lengths and distances.
    public let preferences: DisplayPreferences

    /// "typical for you" is only said from this many similar runs; with fewer the copy says how many there were.
    public static let runsNeededForTypical = 3

    /// Creates copy for the given display preferences.
    public init(preferences: DisplayPreferences = DisplayPreferences()) {
        self.preferences = preferences
    }

    // MARK: - Names and numbers

    /// The metric's name without the "(Watch)" tag, which is redundant on screens that only show Watch data:
    /// "Contact time". Core's `MetricID.displayName` stays the single source of the name.
    public func metricName(_ metric: MetricID) -> String {
        let name = metric.displayName
        let tag = " (Watch)"
        return name.hasSuffix(tag) ? String(name.dropLast(tag.count)) : name
    }

    /// A signed change in the metric's unit: "+14 ms", "−0.3 cm" (inches for imperial lengths).
    public func change(_ value: Double, for metric: MetricID) -> String {
        UnitFormat.signedDelta(value, unit: metric.unit, system: preferences.units)
    }

    /// A value in the metric's unit: "238 ms".
    public func value(_ value: Double, for metric: MetricID) -> String {
        UnitFormat.value(value, unit: metric.unit, system: preferences.units)
    }

    /// "pace-adjusted", or "pace- and grade-adjusted" when the route's grade was in the model.
    public func adjustmentPhrase(gradeAdjusted: Bool) -> String {
        gradeAdjusted ? "pace- and grade-adjusted" : "pace-adjusted"
    }

    // MARK: - Form Drift

    /// The one-line result for a metric.
    ///
    /// - Clear change: "Contact time +14 ms by the end, pace-adjusted (typical for you: +6 ms)".
    /// - Interval includes zero: "Contact time: no clear change by the end, pace-adjusted (+3 ms is within noise)".
    /// - No interval could be computed: the number, and that there is not enough to go on to call it real.
    /// - No data: what is missing (`unavailableText`).
    public func headline(for estimate: DriftEstimate) -> String {
        let name = metricName(estimate.metric)
        guard estimate.isAvailable, let drift = estimate.drift else {
            return unavailableText(estimate.unavailableReason ?? .fitFailed, metric: estimate.metric)
        }
        let adjusted = adjustmentPhrase(gradeAdjusted: estimate.gradeAdjusted)
        let delta = change(drift, for: estimate.metric)
        let typical = typicalPhrase(for: estimate)
        guard estimate.interval95 != nil else {
            let note = "not enough to go on to call it a real change"
            return "\(name) \(delta) by the end, \(adjusted) (\(typical.map { "\(note); \($0)" } ?? note))"
        }
        guard estimate.isDistinguishableFromZero else {
            let note = "\(delta) is within noise"
            return "\(name): no clear change by the end, \(adjusted) (\(typical.map { "\(note); \($0)" } ?? note))"
        }
        return "\(name) \(delta) by the end, \(adjusted)" + (typical.map { " (\($0))" } ?? "")
    }

    /// The supporting line under a headline: the 95 % range and how much data it rests on. `nil` when the
    /// estimate has no number.
    public func detail(for estimate: DriftEstimate) -> String? {
        guard estimate.isAvailable, estimate.drift != nil else { return nil }
        let readings = "\(estimate.sampleCount) readings"
        guard let interval = estimate.interval95 else { return "From \(readings). No 95% range could be worked out." }
        return "95% range \(change(interval.lower, for: estimate.metric)) to \(change(interval.upper, for: estimate.metric)), from \(readings)."
    }

    /// "typical for you: +6 ms" from three similar runs; with one or two, how many there were. `nil` with none.
    public func typicalPhrase(for estimate: DriftEstimate) -> String? {
        guard let typical = estimate.typicalDrift, estimate.similarRunCount > 0 else { return nil }
        let delta = change(typical, for: estimate.metric)
        if estimate.similarRunCount >= Self.runsNeededForTypical { return "typical for you: \(delta)" }
        return estimate.similarRunCount == 1 ? "your one similar run: \(delta)" : "your \(estimate.similarRunCount) similar runs: \(delta)"
    }

    /// Why a metric has no drift number.
    public func unavailableText(_ reason: DriftUnavailableReason, metric: MetricID) -> String {
        let name = metricName(metric)
        switch reason {
        case .workoutTooShort:
            return "\(name): this run is under 30 minutes, which is not enough to go on."
        case .tooFewSamples:
            return "\(name): too few readings in this run, not enough to go on."
        case .noSpeedData:
            return "\(name): this run has no speed data, so changes can't be pace-adjusted."
        case .treadmillNotSupported:
            return "\(name): Form Drift isn't available for treadmill runs yet."
        case .metricNotRecorded:
            return "\(name): not recorded on this run."
        case .fitFailed:
            return "\(name): the readings from this run didn't fit a steady trend, so no change is shown."
        }
    }

    /// Shown once under a report when contact time, bounce or stride length were not recorded.
    public static let watchRequirementNote =
        "Contact time, bounce and stride length come from Apple Watch SE or Series 6 and later, on outdoor runs."

    /// Every line of a report, in order: one headline per metric, then the race lines for a race report.
    public func lines(for report: DriftReport) -> [String] {
        report.estimates.map(headline(for:)) + raceLines(for: report)
    }

    // MARK: - Race report

    /// "Contact time began to drift around km 15." (or "around mile 9" for imperial units).
    public func changePointLine(_ changePoint: DriftChangePoint) -> String {
        "\(metricName(changePoint.metric)) began to drift around \(distanceMarker(kilometer: changePoint.kilometer))."
    }

    /// Said for a metric with a drift but no supported onset.
    public func noChangePointLine(for metric: MetricID) -> String {
        "\(metricName(metric)): no clear point where drift began."
    }

    /// The race-report lines: where each metric's drift began, or that no clear point was found, for every
    /// metric the report could measure. Empty for a report that is not a race report.
    public func raceLines(for report: DriftReport) -> [String] {
        guard report.isRaceReport else { return [] }
        return report.estimates.filter(\.isAvailable).map { estimate in
            if let changePoint = report.changePoints.first(where: { $0.metric == estimate.metric }) {
                return changePointLine(changePoint)
            }
            return noChangePointLine(for: estimate.metric)
        }
    }

    /// "km 15" or "mile 9": the whole kilometre (or mile) the point falls nearest to, never below 1.
    public func distanceMarker(kilometer: Double) -> String {
        switch preferences.units {
        case .metric:
            return "km " + NumberText.fixed(max(1, kilometer.rounded()), decimals: 0)
        case .imperial:
            return "mile " + NumberText.fixed(max(1, UnitConversion.miles(fromKilometers: kilometer).rounded()), decimals: 0)
        }
    }

    // MARK: - Fresh vs Tired

    /// The one-line result for a metric.
    ///
    /// - Clear difference: "Contact time: 238 ms fresh, 251 ms tired at the same pace (+13 ms)".
    /// - Interval includes zero: "Contact time: no clear difference between fresh and tired at the same pace (+3 ms is within noise)".
    public func headline(for comparison: FreshVsTiredComparison) -> String {
        let name = metricName(comparison.metric)
        guard comparison.isAvailable, let difference = comparison.difference, let fresh = comparison.freshValue,
              let tired = comparison.tiredValue else {
            return unavailableText(comparison.unavailableReason ?? .fitFailed, metric: comparison.metric)
        }
        let delta = change(difference, for: comparison.metric)
        let samePace = comparison.gradeAdjusted ? "at the same pace and grade" : "at the same pace"
        guard comparison.interval95 != nil else {
            return "\(name): \(value(fresh, for: comparison.metric)) fresh, \(value(tired, for: comparison.metric)) tired \(samePace) "
                + "(\(delta); not enough to go on to call it a real change)"
        }
        guard comparison.isDistinguishableFromZero else {
            return "\(name): no clear difference between fresh and tired \(samePace) (\(delta) is within noise)"
        }
        return "\(name): \(value(fresh, for: comparison.metric)) fresh, \(value(tired, for: comparison.metric)) tired \(samePace) (\(delta))"
    }

    /// Which parts of the run were compared: "First 13 min (after a 2 min lead-in) against the last 13 min."
    public func windowsLine(for report: FreshVsTiredReport) -> String {
        let fresh = minutes(report.freshEndSeconds - report.freshStartSeconds)
        let tired = minutes(report.workout.durationSeconds - report.tiredStartSeconds)
        let leadIn = report.freshStartSeconds >= 30 ? " (after a \(minutes(report.freshStartSeconds)) min lead-in)" : ""
        return "First \(fresh) min\(leadIn) against the last \(tired) min."
    }

    private func minutes(_ seconds: TimeInterval) -> String {
        NumberText.fixed(max(0, seconds) / 60, decimals: 0)
    }

    // MARK: - Fixed strings

    /// Section title.
    public static let formDriftTitle = "Form Drift"
    /// One-line explanation under the title.
    public static let formDriftSubtitle = "How your form changed from the start of this run to the end, with pace taken into account."
    /// Section title.
    public static let raceReportTitle = "Race report"
    /// Section title.
    public static let freshVsTiredTitle = "Fresh vs Tired"
    /// One-line explanation under the title.
    public static let freshVsTiredSubtitle = "The start of this run against the end, compared at the same pace."
    /// Shown where Watch data comes from.
    public static let dataSourceNote = "From your Apple Watch, read from Health on this iPhone. Formline never writes to Health."
    /// Shown when Health data does not exist on the device.
    public static let healthUnavailable = "Health data isn't available on this device."
    /// Shown when no running workouts were found.
    public static let noRuns = "No running workouts found yet. Form Drift needs runs of at least 30 minutes recorded with Apple Watch."

    /// Every fixed string above, for copy linting.
    public static let fixedStrings: [String] = [
        formDriftTitle, formDriftSubtitle, raceReportTitle, freshVsTiredTitle, freshVsTiredSubtitle, dataSourceNote,
        healthUnavailable, noRuns, watchRequirementNote,
    ]
}
