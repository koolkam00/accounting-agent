import Core
import XCTest
@testable import Coaching

/// The comparison summary against a second, independent statement of the §4.7 verdict rules, over a few hundred
/// generated comparisons. The generator is a fixed linear congruential sequence: no randomness, no clock.
final class ComparisonIndependentTests: XCTestCase {
    private struct Sequence {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    private let metrics: [MetricID] = [.cadence, .footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion,
                                       .trunkLean, .verticalOscillation, .verticalRatio, .groundContactTime, .dutyFactor]
    private let text = StandardMetricText()
    private let composer = SummaryComposer()

    private func quote(_ change: MetricComparison) -> String {
        "\(change.metric.displayName) \(text.deltaText(change.delta ?? .nan, for: change.metric)) (smallest real change: \(text.magnitudeText(change.minimumDetectableChange ?? .nan, for: change.metric)))"
    }

    private func generated(_ sequence: inout Sequence) -> (comparison: SessionComparison, focus: [MetricID]) {
        var pool = metrics
        var changes: [MetricComparison] = []
        for _ in 0..<(1 + sequence.next(8)) {
            let metric = pool.remove(at: sequence.next(pool.count))
            let mdc = Double(1 + sequence.next(8))
            let delta = Double(sequence.next(41) - 20) / 2
            let verdicts: [ComparisonVerdict?] = [.realChange, .withinNoise, .withinNoise, .notComparable, nil]
            let verdict = verdicts[sequence.next(verdicts.count)]
            let hasNumbers = verdict != nil || sequence.next(2) == 0
            changes.append(MetricComparison(metric: metric, before: hasNumbers ? 20 : nil, after: hasNumbers ? 20 + delta : nil,
                                            delta: hasNumbers ? delta : nil, minimumDetectableChange: mdc, verdict: verdict))
        }
        let blockers: [ComparabilityIssue] = sequence.next(5) == 0 ? [ComparabilityIssue.allCases[sequence.next(ComparabilityIssue.allCases.count)]] : []
        let cautions: [ComparabilityIssue] = sequence.next(3) == 0 ? [.analysisVersionDiffers] : []
        let focus = sequence.next(2) == 0 ? [metrics[sequence.next(metrics.count)]] : []
        return (Fixture.comparison(changes, blockers: blockers, cautions: cautions), focus)
    }

    /// §4.7: "Comparable, |Δ| > MDC → realChange. Comparable, |Δ| ≤ MDC → withinNoise. Otherwise notComparable.
    /// Low-confidence metrics in either session → no verdict."
    func testSummaryFollowsTheVerdictsAndQuotesOnlyWhatHasOne() {
        var sequence = Sequence(state: 20_261_129)
        var seen = Set<String>()
        for _ in 0..<400 {
            let (comparison, focus) = generated(&sequence)
            let summary = composer.comparisonSummary(for: comparison, focusMetrics: focus)
            let real = comparison.metrics.filter { $0.verdict == .realChange }
            let noise = comparison.metrics.filter { $0.verdict == .withinNoise }
            let quoted = comparison.metrics.filter { change in summary.paragraphs.contains { $0.contains(quote(change)) } }
            let label = summary.allStrings.joined(separator: " | ")

            if !comparison.comparability.blockers.isEmpty {
                seen.insert("notComparable")
                XCTAssertEqual(summary.overall, .notComparable, label)
                XCTAssertEqual(summary.headline, "Not comparable")
                XCTAssertEqual(summary.allStrings.flatMap(GeneratedSummaryValidator.numbers(in:)), [], "no change is reported: \(label)")
                XCTAssertTrue(quoted.isEmpty)
            } else if !real.isEmpty {
                seen.insert("realChange")
                XCTAssertEqual(summary.overall, .realChange, label)
                XCTAssertTrue(summary.headline.hasPrefix("Real change: "), label)
                XCTAssertEqual(Set(quoted.map(\.metric)).subtracting(real.map(\.metric)), [], "only real changes are quoted: \(label)")
                XCTAssertEqual(quoted.count, min(3, real.count), label)
                // The earlier Focus leads when it moved; otherwise the largest change relative to its smallest real change.
                let leader: MetricComparison?
                if let focused = real.first(where: { focus.contains($0.metric) }) {
                    leader = focused
                } else {
                    leader = real.max { lhs, rhs in
                        let left = abs(lhs.delta ?? 0) / (lhs.minimumDetectableChange ?? 1)
                        let right = abs(rhs.delta ?? 0) / (rhs.minimumDetectableChange ?? 1)
                        return left == right ? lhs.metric.rawValue > rhs.metric.rawValue : left < right
                    }
                }
                XCTAssertTrue(summary.paragraphs[0].hasPrefix(quote(leader ?? real[0])), "\(focus) \(label)")
                XCTAssertTrue(summary.headline.hasPrefix("Real change: " + (leader ?? real[0]).metric.displayName), label)
                XCTAssertEqual(summary.paragraphs.contains("Everything else that could be compared is within noise."), !noise.isEmpty, label)
            } else if !noise.isEmpty {
                seen.insert("withinNoise")
                XCTAssertEqual(summary.overall, .withinNoise, label)
                XCTAssertEqual(summary.headline, "Within noise")
                XCTAssertEqual(quoted.count, 1, label)
                XCTAssertEqual(quoted.first?.verdict, .withinNoise, label)
                XCTAssertFalse(summary.allStrings.contains { $0.contains("it is a real change") }, label)
            } else {
                seen.insert("none")
                XCTAssertNil(summary.overall, label)
                XCTAssertEqual(summary.headline, "Not enough to go on")
                XCTAssertEqual(summary.paragraphs.flatMap(GeneratedSummaryValidator.numbers(in:)), [], label)
            }

            // Whenever a change is quoted, its smallest real change is quoted with it; a change with no verdict
            // or a "not comparable" verdict is never quoted.
            for change in quoted {
                XCTAssertTrue(change.verdict == .realChange || change.verdict == .withinNoise, label)
            }
            XCTAssertEqual(summary.caveats.contains { $0.contains("no verdict") }, comparison.comparability.blockers.isEmpty
                && comparison.metrics.contains { $0.verdict == nil }, label)
            XCTAssertEqual(CopySafety.violations(in: label), [])
        }
        XCTAssertEqual(seen, ["notComparable", "realChange", "withinNoise", "none"], "the sequence reaches every outcome")
    }

    /// A change of 3.4 spm against a smallest real change of 3 spm is a real change, but both read "3 spm".
    /// The sentence must not say "more than" next to two equal numbers; and "within noise" is |Δ| ≤ MDC, so a
    /// change equal to the smallest real change is "no larger than" it, not "smaller than" it.
    func testRoundedNumbersNeverContradictTheSentenceAroundThem() {
        let barely = Fixture.comparison([Fixture.change(.cadence, before: 160, after: 163.4, mdc: 3, verdict: .realChange)])
        XCTAssertEqual(composer.comparisonSummary(for: barely).paragraphs[0],
                       "Cadence +3 spm (smallest real change: 3 spm). That is just over the smallest real change, so it is a real change.")
        let clearly = Fixture.comparison([Fixture.change(.cadence, before: 160, after: 164, mdc: 3, verdict: .realChange)])
        XCTAssertEqual(composer.comparisonSummary(for: clearly).paragraphs[0],
                       "Cadence +4 spm (smallest real change: 3 spm). That is more than the smallest real change, so it is a real change.")

        let equal = Fixture.comparison([Fixture.change(.groundContactTime, before: 240, after: 232, mdc: 8, verdict: .withinNoise)])
        let summary = composer.comparisonSummary(for: equal)
        XCTAssertEqual(summary.paragraphs[1], "For example: Ground contact time −8 ms (smallest real change: 8 ms).")
        XCTAssertTrue(summary.paragraphs[0].contains("no larger than the smallest real change"), summary.paragraphs[0])
        XCTAssertFalse(summary.paragraphs[0].contains("smaller than"), summary.paragraphs[0])

        // Over generated real changes: "more than" never sits next to two numbers that read the same.
        var sequence = Sequence(state: 99)
        for _ in 0..<300 {
            let (comparison, focus) = generated(&sequence)
            for paragraph in composer.comparisonSummary(for: comparison, focusMetrics: focus).paragraphs where paragraph.contains("That is more than") {
                let numbers = GeneratedSummaryValidator.numbers(in: paragraph).map { $0.replacingOccurrences(of: "\u{2212}", with: "") }
                XCTAssertEqual(numbers.count, 2, paragraph)
                XCTAssertNotEqual(numbers.first, numbers.last, paragraph)
            }
        }
    }

    /// A summary is the same whatever order the metrics arrive in.
    func testOrderOfTheMetricsDoesNotChangeTheSummary() {
        var sequence = Sequence(state: 7)
        for _ in 0..<100 {
            let (comparison, focus) = generated(&sequence)
            var reversed = comparison
            reversed.metrics.reverse()
            XCTAssertEqual(composer.comparisonSummary(for: comparison, focusMetrics: focus),
                           composer.comparisonSummary(for: reversed, focusMetrics: focus))
        }
    }
}
