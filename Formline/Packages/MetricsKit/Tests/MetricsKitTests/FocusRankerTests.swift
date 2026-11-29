import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// Spec §4.8 as completed by contract C1.
final class FocusRankerTests: XCTestCase {
    private let ranker = FocusRanker()

    /// A value sitting `distance` band widths above (positive) or below (negative) its reference band.
    private func value(_ metric: MetricID, outsideBy distance: Double, tier: ConfidenceTier = .high, grades: [EvidenceGrade]? = nil) -> MetricValue {
        var band = Samples.referenceBand(for: metric) ?? AppliedBand(primary: ValueInterval(lower: 10, upper: 20), source: .population, grades: [.c])
        if let grades { band.grades = grades }
        let number = distance >= 0 ? band.primary.upper + distance * band.primary.width : band.primary.lower + distance * band.primary.width
        return Samples.metricValue(metric, value: number, tier: tier, band: .some(band))
    }

    private func typical(_ metrics: [MetricID], tier: ConfidenceTier = .high) -> [MetricValue] {
        metrics.map { Samples.metricValue($0, tier: tier) }
    }

    // MARK: - Candidates

    func testOneClearProblemIsTheFocus() {
        let metrics = Samples.typicalMetrics(overrides: [.verticalOscillation: 12])    // band 6–10 → 0.5 widths above
        let focus = ranker.rank(metrics)
        XCTAssertEqual(focus.state, .priorities)
        XCTAssertEqual(focus.items.map(\.metric), [.verticalOscillation])
        XCTAssertEqual(focus.items.first?.direction, .aboveBand)
        XCTAssertEqual(focus.items.first?.distanceOutside ?? 0, 0.5, accuracy: 1e-9)
        // Score = distanceOutside × gradeWeight (C 0.6) × confidenceWeight (high 1.0).
        XCTAssertEqual(focus.items.first?.score ?? 0, 0.5 * 0.6 * 1.0, accuracy: 1e-9)
    }

    /// "Candidates: confidence ≥ medium AND status watch or outside."
    func testCandidatesNeedMediumConfidenceAndAWatchOrOutsideStatus() {
        // Low confidence: never a Focus, however far outside.
        let low = ranker.rank(typical([.cadence, .kneeFlexionAtIC, .trunkLean, .groundContactTime]) + [value(.footLandingDistance, outsideBy: 3, tier: .low)])
        XCTAssertEqual(low.state, .nothingStandsOut)
        XCTAssertEqual(low.items, [])
        // Not reported: likewise.
        let missing = ranker.rank(typical([.cadence, .kneeFlexionAtIC, .trunkLean, .groundContactTime]) + [Samples.metricValue(.footLandingDistance, tier: .notReported)])
        XCTAssertEqual(missing.state, .nothingStandsOut)
        // Watch counts.
        let watch = ranker.rank([value(.trunkLean, outsideBy: 0.1, tier: .medium)])
        XCTAssertEqual(watch.items.map(\.metric), [.trunkLean])
        XCTAssertEqual(watch.items.first?.score ?? 0, 0.1 * 0.8 * 0.85, accuracy: 1e-9, "grade B 0.8 × medium 0.85")
        // Below the band.
        let below = ranker.rank([value(.cadence, outsideBy: -0.4)])
        XCTAssertEqual(below.items.first?.direction, .belowBand)
        XCTAssertEqual(below.items.first?.distanceOutside ?? 0, 0.4, accuracy: 1e-9)
    }

    /// "excluding S9, S11 (speed and step length) and observation metrics"; Apple Watch metrics are never candidates.
    func testExcludedMetricsAreNeverTheFocus() {
        let excluded: [MetricID] = [.footStrikeAngle, .speed, .stepLength, .neckFlexion, .armCrossover,
                                    .watchCadence, .watchGroundContactTime, .watchVerticalOscillation, .watchHeartRate]
        for metric in excluded {
            XCTAssertTrue(metric.isExcludedFromFocus, metric.rawValue)
            var forced = value(metric, outsideBy: 2)
            forced.status = .outside
            forced.distanceOutside = 2
            let focus = ranker.rank([forced] + typical([.cadence, .kneeFlexionAtIC, .trunkLean, .groundContactTime]))
            XCTAssertEqual(focus.items, [], "\(metric.rawValue) must never be a Focus")
            XCTAssertEqual(focus.state, .nothingStandsOut)
        }
    }

    /// S12: "a Focus only if elbow range < 20°".
    func testElbowRangeIsAFocusOnlyBelowTwentyDegrees() {
        func elbow(_ degrees: Double) -> MetricValue {
            var value = Samples.metricValue(.elbowRange, value: degrees, tier: .medium, band: .some(nil))
            value.status = .watch
            return value
        }
        XCTAssertEqual(ranker.rank([elbow(15)]).items.map(\.metric), [.elbowRange])
        XCTAssertEqual(ranker.rank([elbow(19.9)]).items.map(\.metric), [.elbowRange])
        XCTAssertEqual(ranker.rank([elbow(20)]).items, [])
        XCTAssertEqual(ranker.rank([elbow(35)]).items, [])
    }

    // MARK: - Score

    /// "Score = distanceOutside × gradeWeight × confidenceWeight, gradeWeight A 1.0 / B 0.8 / C 0.6 (use the band's
    /// weakest grade), confidenceWeight high 1.0 / medium 0.85."
    func testScoreWeights() {
        XCTAssertEqual(FocusRanker.gradeWeight(.a), 1.0)
        XCTAssertEqual(FocusRanker.gradeWeight(.b), 0.8)
        XCTAssertEqual(FocusRanker.gradeWeight(.c), 0.6)
        XCTAssertEqual(FocusRanker.confidenceWeight(.high), 1.0)
        XCTAssertEqual(FocusRanker.confidenceWeight(.medium), 0.85)
        XCTAssertEqual(FocusRanker.confidenceWeight(.low), 0)
        // A "B/C" band is weighted by its weakest grade, C.
        let mixed = ranker.rank([value(.kneeFlexionAtIC, outsideBy: 1, tier: .medium, grades: [.b, .c])])
        XCTAssertEqual(mixed.items.first?.score ?? 0, 1 * 0.6 * 0.85, accuracy: 1e-9)
        let strong = ranker.rank([value(.kneeFlexionAtIC, outsideBy: 1, tier: .high, grades: [.a])])
        XCTAssertEqual(strong.items.first?.score ?? 0, 1.0, accuracy: 1e-9)
        // A better-evidenced, more confident metric outranks one that is further outside.
        let ranked = ranker.rank([value(.verticalOscillation, outsideBy: 0.5, tier: .medium, grades: [.c]),     // 0.255
                                  value(.peakStanceKneeFlexion, outsideBy: 0.4, tier: .high, grades: [.b])])    // 0.32
        XCTAssertEqual(ranked.items.map(\.metric), [.peakStanceKneeFlexion, .verticalOscillation])
    }

    // MARK: - Clusters

    /// "Related metrics collapse to one Focus (keep the higher score)."
    func testRelatedMetricsCollapseToOneFocus() {
        let clusters: [(MetricID, MetricID)] = [
            (.footLandingDistance, .shankAngleAtIC), (.kneeFlexionAtIC, .peakStanceKneeFlexion), (.verticalOscillation, .verticalRatio),
            (.groundContactTime, .dutyFactor), (.pelvicDropLeft, .pelvicDropRight), (.kneeFrontalAngleLeft, .kneeFrontalAngleRight),
        ]
        for (first, second) in clusters {
            let weaker = value(first, outsideBy: 0.5, grades: [.b])
            let stronger = value(second, outsideBy: 0.9, grades: [.b])
            for order in [[weaker, stronger], [stronger, weaker]] {
                let focus = ranker.rank(order)
                XCTAssertEqual(focus.items.map(\.metric), [second], "\(first.rawValue) and \(second.rawValue) are one Focus")
            }
        }
        // Two clusters and a loner → at most two items, one per cluster.
        let focus = ranker.rank([value(.footLandingDistance, outsideBy: 1.0, grades: [.b]), value(.shankAngleAtIC, outsideBy: 0.9, grades: [.b]),
                                 value(.verticalOscillation, outsideBy: 0.95, grades: [.b]), value(.verticalRatio, outsideBy: 0.9, grades: [.b]),
                                 value(.trunkLean, outsideBy: 0.8, grades: [.b])])
        XCTAssertEqual(focus.items.map(\.metric), [.footLandingDistance, .verticalOscillation])
    }

    // MARK: - Second item, maximum of two

    /// "Pick the top 1; add a second only if its score ≥ 0.5 × the top score. Never more than 2."
    func testSecondItemThreshold() {
        func focus(second distance: Double) -> [MetricID] {
            ranker.rank([value(.cadence, outsideBy: 1.0, grades: [.c]), value(.trunkLean, outsideBy: distance, grades: [.c])]).items.map(\.metric)
        }
        XCTAssertEqual(focus(second: 0.5), [.cadence, .trunkLean], "exactly half the top score is enough")
        XCTAssertEqual(focus(second: 0.75), [.cadence, .trunkLean])
        XCTAssertEqual(focus(second: 0.49), [.cadence], "less than half: one Focus only")
        // Never more than two, however many qualify.
        let many = ranker.rank([value(.cadence, outsideBy: 1.0), value(.trunkLean, outsideBy: 1.0), value(.verticalOscillation, outsideBy: 1.0),
                                value(.kneeFlexionAtIC, outsideBy: 1.0), value(.groundContactTime, outsideBy: 1.0)])
        XCTAssertEqual(many.items.count, 2)
        XCTAssertEqual(FocusSelection.maximumItems, 2)
    }

    // MARK: - Ties

    /// "Ties break by stronger evidence grade, then by MetricID.rawValue."
    func testTiesBreakByEvidenceThenByKey() {
        // Same score (0.48): grade B × 0.6 widths vs grade C × 0.8 widths. The stronger grade goes first.
        let byGrade = ranker.rank([value(.cadence, outsideBy: 0.8, grades: [.c]), value(.trunkLean, outsideBy: 0.6, grades: [.b])])
        XCTAssertEqual(byGrade.items.map(\.metric), [.trunkLean, .cadence])
        XCTAssertEqual(byGrade.items[0].score, byGrade.items[1].score, accuracy: 1e-12)
        // Same score and grade: the smaller catalog key goes first, whatever the input order.
        let first = value(.trunkLean, outsideBy: 0.5, grades: [.c])        // S6
        let second = value(.cadence, outsideBy: 0.5, grades: [.c])         // S1
        let third = value(.groundContactTime, outsideBy: 0.5, grades: [.c])    // S8
        for order in [[first, second, third], [third, first, second], [second, third, first]] {
            XCTAssertEqual(ranker.rank(order).items.map(\.metric), [.cadence, .trunkLean])
        }
    }

    // MARK: - Empty states

    /// "No candidates and ≥ 4 metrics at ≥ medium confidence → nothingStandsOut; fewer → notEnoughConfidence."
    func testBothEmptyStates() {
        XCTAssertEqual(ranker.rank(Samples.typicalMetrics()).state, .nothingStandsOut)
        XCTAssertEqual(ranker.rank(typical([.cadence, .kneeFlexionAtIC, .trunkLean, .groundContactTime], tier: .medium)).state, .nothingStandsOut)
        XCTAssertEqual(ranker.rank(typical([.cadence, .kneeFlexionAtIC, .trunkLean])).state, .notEnoughConfidence, "three confident metrics are too few")
        XCTAssertEqual(ranker.rank(Samples.typicalMetrics(tier: .low)).state, .notEnoughConfidence)
        XCTAssertEqual(ranker.rank([]).state, .notEnoughConfidence)
        let mostlyMissing = typical([.cadence, .kneeFlexionAtIC, .trunkLean]) + [Samples.metricValue(.groundContactTime, tier: .notReported),
                                                                                 Samples.metricValue(.verticalOscillation, tier: .low)]
        XCTAssertEqual(ranker.rank(mostlyMissing).state, .notEnoughConfidence)
        XCTAssertEqual(ranker.rank(mostlyMissing).items, [])
        // With a candidate the state is "priorities", however few metrics there are.
        XCTAssertEqual(ranker.rank([value(.cadence, outsideBy: 1)]).state, .priorities)
    }

    func testRankingIsDeterministicAndIgnoresDuplicates() {
        let metrics = [value(.cadence, outsideBy: 0.7), value(.trunkLean, outsideBy: 0.6), value(.verticalOscillation, outsideBy: 0.9),
                       value(.cadence, outsideBy: 5)]     // a duplicate of S1: the first one counts
        let expected = ranker.rank(metrics)
        XCTAssertEqual(ranker.rank(metrics), expected)
        XCTAssertEqual(expected.items.map(\.metric), [.verticalOscillation, .trunkLean])
    }

    /// End to end: the overstrider's Focus is the "reaching" cluster and cadence; S9 never appears.
    func testFocusOfASyntheticOverstrider() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.overstrider.clip(fps: 240), catalog: try Fixtures.catalog())
        let focus = ranker.rank(Array(scenario.values.values))
        XCTAssertEqual(focus.state, .priorities)
        XCTAssertLessThanOrEqual(focus.items.count, 2)
        let reaching: Set<MetricID> = [.footLandingDistance, .shankAngleAtIC]
        XCTAssertEqual(focus.items.filter { reaching.contains($0.metric) }.count, 1, "S2 and S3 collapse into one Focus")
        XCTAssertFalse(focus.items.contains { $0.metric == .footStrikeAngle || $0.metric == .speed || $0.metric == .stepLength })
        // A typical runner has nothing to fix.
        let typical = try Scenario(SyntheticRunnerConfig.typical.clip(fps: 240), catalog: try Fixtures.catalog())
        XCTAssertEqual(ranker.rank(Array(typical.values.values)), FocusSelection(state: .nothingStandsOut))
    }
}
