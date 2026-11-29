import Core
import Foundation

/// Picks the one or two priorities of a session — the Focus that replaces any composite score (spec §4.8,
/// completed by contract C1).
///
/// - **Candidates:** confidence ≥ medium AND status `watch` or `outside`, excluding S9, S11 (speed and step
///   length), observation metrics and Apple Watch metrics (`MetricID.isExcludedFromFocus`). The arm swing range
///   (S12) is a candidate only when it is below 20°.
/// - **Score** = `distanceOutside × gradeWeight × confidenceWeight`; grade A 1.0 / B 0.8 / C 0.6 using the
///   band's weakest grade; confidence high 1.0 / medium 0.85. The score orders candidates and is never shown.
/// - **Related metrics collapse** to one Focus, keeping the higher score: {S2, S3}, {S4, S5}, {S7, S7.ratio},
///   {S8, S8.duty}, {R1 left, right}, {R2 left, right}.
/// - The top candidate is the Focus; a second is added only if its score is at least half the top score.
///   Never more than two.
/// - **Ties** go to the stronger evidence grade, then to the smaller `MetricID.rawValue`.
/// - **No candidates:** `.nothingStandsOut` with at least 4 metrics at medium confidence or better, otherwise
///   `.notEnoughConfidence`.
public struct FocusRanker: Sendable {
    /// Metrics that describe the same thing; only the strongest of a group can be a Focus.
    public static let clusters: [[MetricID]] = [
        [.footLandingDistance, .shankAngleAtIC],
        [.kneeFlexionAtIC, .peakStanceKneeFlexion],
        [.verticalOscillation, .verticalRatio],
        [.groundContactTime, .dutyFactor],
        [.pelvicDropLeft, .pelvicDropRight],
        [.kneeFrontalAngleLeft, .kneeFrontalAngleRight],
    ]
    /// A second Focus needs at least this share of the top score.
    public static let secondItemShare = 0.5
    /// Metrics at medium confidence or better needed to say "nothing stands out".
    public static let minimumConfidentMetrics = 4
    /// Spec S12: "a Focus only if elbow range < 20°".
    public static let elbowRangeFocusBelowDegrees = 20.0

    public init() {}

    /// A 1.0 / B 0.8 / C 0.6.
    public static func gradeWeight(_ grade: EvidenceGrade) -> Double {
        switch grade {
        case .a: 1.0
        case .b: 0.8
        case .c: 0.6
        }
    }

    /// 0 below `medium`: such values are never candidates.
    public static func confidenceWeight(_ tier: ConfidenceTier) -> Double {
        switch tier {
        case .high: 1.0
        case .medium: 0.85
        case .low, .notReported: 0
        }
    }

    /// The Focus for one session's metrics. Deterministic: the order of `metrics` does not matter (if a metric
    /// appears twice, the first occurrence counts).
    public func rank(_ metrics: [MetricValue]) -> FocusSelection {
        var seen: Set<MetricID> = []
        let unique = metrics.filter { seen.insert($0.metric).inserted }
        var best: [Int: Candidate] = [:]
        for value in unique {
            guard let candidate = Candidate(value) else { continue }
            let group = Self.group(of: candidate.metric)
            if let current = best[group], !candidate.ranksBefore(current) { continue }
            best[group] = candidate
        }
        let ranked = best.values.sorted { $0.ranksBefore($1) }
        guard let top = ranked.first else {
            let confident = unique.filter { $0.isReported && $0.confidence.tier >= .medium }.count
            return FocusSelection(state: confident >= Self.minimumConfidentMetrics ? .nothingStandsOut : .notEnoughConfidence)
        }
        var items = [top.item]
        if ranked.count > 1, ranked[1].score >= Self.secondItemShare * top.score {
            items.append(ranked[1].item)
        }
        return FocusSelection(state: .priorities, items: Array(items.prefix(FocusSelection.maximumItems)))
    }

    /// Index of the metric's cluster, or a private group for a metric that stands alone.
    private static func group(of metric: MetricID) -> Int {
        if let index = clusters.firstIndex(where: { $0.contains(metric) }) { return index }
        return clusters.count + (MetricID.allCases.firstIndex(of: metric) ?? 0)
    }

    private struct Candidate {
        let metric: MetricID
        let score: Double
        let distanceOutside: Double
        let direction: FocusDirection
        let grade: EvidenceGrade

        init?(_ value: MetricValue) {
            guard value.isReported, let number = value.value, value.confidence.tier >= .medium,
                  value.status == .watch || value.status == .outside,
                  !value.metric.isExcludedFromFocus else { return nil }
            if value.metric == .elbowRange, number >= FocusRanker.elbowRangeFocusBelowDegrees { return nil }
            metric = value.metric
            // A band with no grade attached is ranked as the weakest grade.
            grade = value.band?.weakestGrade ?? .c
            distanceOutside = max(0, value.distanceOutside)
            // Rounded to nine decimals, so two scores that are equal on paper are equal here too and reach the
            // tie-break rules instead of being ordered by floating-point dust.
            let raw = distanceOutside * FocusRanker.gradeWeight(grade) * FocusRanker.confidenceWeight(value.confidence.tier)
            score = (raw * 1e9).rounded() / 1e9
            if let band = value.band?.primary {
                let middle = (band.lower + band.upper) / 2
                direction = number > band.upper || (number >= band.lower && number > middle) ? .aboveBand : .belowBand
            } else {
                direction = .belowBand
            }
        }

        var item: FocusItem {
            FocusItem(metric: metric, direction: direction, distanceOutside: distanceOutside, score: score)
        }

        /// Higher score first; then stronger evidence; then the smaller catalog key.
        func ranksBefore(_ other: Candidate) -> Bool {
            if score != other.score { return score > other.score }
            if grade != other.grade { return grade > other.grade }
            return metric.rawValue < other.metric.rawValue
        }
    }
}
