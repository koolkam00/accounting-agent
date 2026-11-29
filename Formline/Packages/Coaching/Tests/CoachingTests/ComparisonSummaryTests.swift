import Core
import XCTest
@testable import Coaching

final class ComparisonSummaryTests: XCTestCase {
    private let composer = SummaryComposer()

    /// §4.7: "Comparable, |Δ| > MDC → realChange." The summary quotes the smallest real change.
    func testRealChangeQuotesTheSmallestRealChange() {
        let comparison = Fixture.comparison([
            Fixture.change(.cadence, before: 160, after: 166, mdc: 3, verdict: .realChange),
            Fixture.change(.groundContactTime, before: 250, after: 246, mdc: 8, verdict: .withinNoise),
        ])
        let summary = composer.comparisonSummary(for: comparison)
        XCTAssertEqual(summary.overall, .realChange)
        XCTAssertEqual(summary.headline, "Real change: Cadence")
        XCTAssertEqual(summary.paragraphs, [
            "Cadence +6 spm (smallest real change: 3 spm). That is more than the smallest real change, so it is a real change.",
            "Everything else that could be compared is within noise.",
        ])
        XCTAssertEqual(summary.caveats, [])
    }

    /// §4.7: "Comparable, |Δ| ≤ MDC → withinNoise."
    func testWithinNoiseSaysSoAndQuotesTheSmallestRealChange() {
        let comparison = Fixture.comparison([
            Fixture.change(.cadence, before: 170, after: 172, mdc: 3, verdict: .withinNoise),
            Fixture.change(.verticalOscillation, before: 8.4, after: 8.3, mdc: 0.8, verdict: .withinNoise),
        ])
        let summary = composer.comparisonSummary(for: comparison)
        XCTAssertEqual(summary.overall, .withinNoise)
        XCTAssertEqual(summary.headline, "Within noise")
        XCTAssertTrue(summary.paragraphs[0].contains("within noise"))
        XCTAssertEqual(summary.paragraphs[1], "For example: Cadence +2 spm (smallest real change: 3 spm).")
        XCTAssertFalse(summary.allStrings.contains { $0.contains("real change, so") })
    }

    /// §4.7: "Otherwise notComparable." No change is quoted for sessions filmed too differently.
    func testNotComparableExplainsWhatDiffersAndQuotesNoChange() {
        let comparison = Fixture.comparison(
            [Fixture.change(.cadence, before: 160, after: 170, mdc: 3, verdict: .notComparable)],
            blockers: [.differentEnvironment, .differentNearSide, .speedDiffers])
        let summary = composer.comparisonSummary(for: comparison)
        XCTAssertEqual(summary.overall, .notComparable)
        XCTAssertEqual(summary.headline, "Not comparable")
        XCTAssertEqual(summary.paragraphs[1],
                       "What differs: one was on a treadmill and the other outdoors, a different side faced the camera and the running speed was different.")
        XCTAssertTrue(summary.paragraphs[2].contains("same side, same surface, same speed"))
        XCTAssertEqual(summary.allStrings.flatMap(GeneratedSummaryValidator.numbers(in:)), [], "no numbers for sessions that cannot be compared")
    }

    /// §4.7: "Low-confidence metrics in either session → no verdict."
    func testNoVerdictAnywhereIsNotEnoughToGoOn() {
        let comparison = Fixture.comparison([
            MetricComparison(metric: .cadence, before: 160, after: 170, delta: 10, minimumDetectableChange: 3, verdict: nil),
            MetricComparison(metric: .footStrikeAngle, before: nil, after: nil, delta: nil, minimumDetectableChange: 3, verdict: nil),
        ])
        let summary = composer.comparisonSummary(for: comparison)
        XCTAssertNil(summary.overall)
        XCTAssertEqual(summary.headline, "Not enough to go on")
        XCTAssertEqual(summary.caveats.count, 1)
        XCTAssertEqual(summary.paragraphs.flatMap(GeneratedSummaryValidator.numbers(in:)), [], "a change without a verdict is not quoted")
    }

    func testTheEarlierFocusLeadsTheComparison() {
        let comparison = Fixture.comparison([
            Fixture.change(.cadence, before: 160, after: 175, mdc: 3, verdict: .realChange),
            Fixture.change(.footLandingDistance, before: 31, after: 26, mdc: 3, verdict: .realChange),
        ])
        XCTAssertEqual(composer.comparisonSummary(for: comparison).headline, "Real change: Cadence and Foot landing distance",
                       "largest change relative to its smallest real change first")
        let focused = composer.comparisonSummary(for: comparison, focusMetrics: [.footLandingDistance])
        XCTAssertEqual(focused.headline, "Real change: Foot landing distance and Cadence")
        XCTAssertTrue(focused.paragraphs[0].hasPrefix("Foot landing distance −5 % leg length (smallest real change: 3 % leg length)"))

        let noise = Fixture.comparison([
            Fixture.change(.cadence, before: 170, after: 172.5, mdc: 3, verdict: .withinNoise),
            Fixture.change(.footLandingDistance, before: 31, after: 30, mdc: 3, verdict: .withinNoise),
        ])
        XCTAssertTrue(composer.comparisonSummary(for: noise, focusMetrics: [.footLandingDistance]).paragraphs[1].contains("Foot landing distance −1 % leg length"))
    }

    func testAtMostThreeChangesAreQuoted() {
        let metrics: [MetricID] = [.cadence, .footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .trunkLean]
        let comparison = Fixture.comparison(metrics.map { Fixture.change($0, before: 10, after: 30, mdc: 3, verdict: .realChange) })
        let summary = composer.comparisonSummary(for: comparison)
        XCTAssertEqual(summary.paragraphs.filter { $0.contains("smallest real change:") }.count, 3)
        XCTAssertTrue(summary.headline.hasSuffix(" and more"))
        XCTAssertEqual(summary.paragraphs.last, "Other measurements also show a real change; open them for the detail.")
    }

    func testCautionsAndMissingVerdictsBecomeCaveats() {
        let comparison = Fixture.comparison(
            [Fixture.change(.cadence, before: 160, after: 166, mdc: 3, verdict: .realChange),
             MetricComparison(metric: .groundContactTime, before: 250, after: 240, delta: -10, minimumDetectableChange: 8, verdict: nil)],
            cautions: [.analysisVersionDiffers, .perpendicularityDiffers])
        let summary = composer.comparisonSummary(for: comparison)
        XCTAssertEqual(summary.caveats.count, 2)
        XCTAssertEqual(summary.caveats[0], "Worth knowing: the two were analysed with different versions of Formline and the camera angle to your path was different.")
        XCTAssertTrue(summary.caveats[1].contains("no verdict"))
    }

    func testEveryComparabilityIssueHasCopy() {
        let texts = ComparabilityIssue.allCases.map(CaveatCopy.text(for:))
        XCTAssertEqual(Set(texts).count, ComparabilityIssue.allCases.count)
        XCTAssertEqual(CaveatCopy.list([]), "")
        XCTAssertEqual(CaveatCopy.list(["a"]), "a")
        XCTAssertEqual(CaveatCopy.list(["a", "b"]), "a and b")
        XCTAssertEqual(CaveatCopy.list(["a", "b", "c"]), "a, b and c")
    }

    func testMetricsBehindAFlagThatIsOffAreNotQuoted() {
        let comparison = Fixture.comparison([Fixture.change(.pelvicDropLeft, before: 8, after: 4, mdc: 2, verdict: .realChange)])
        XCTAssertNil(SummaryComposer(flags: .defaults).comparisonSummary(for: comparison).overall)
        XCTAssertEqual(SummaryComposer(flags: Fixture.allFlagsOn).comparisonSummary(for: comparison).overall, .realChange)
    }

    func testComparisonUsesTheInjectedNumberFormatting() {
        let imperial = SummaryComposer(text: StandardMetricText(preferences: DisplayPreferences(units: .imperial)))
        let comparison = Fixture.comparison([Fixture.change(.verticalOscillation, before: 10.16, after: 7.62, mdc: 0.8, verdict: .realChange)])
        XCTAssertTrue(imperial.comparisonSummary(for: comparison).paragraphs[0].hasPrefix("Bounce −1.0 in (smallest real change: 0.3 in)"))
    }
}
