import Core
import Foundation
import FormlineResources
import XCTest
@testable import MetricsKit

final class MetricCopyTests: XCTestCase {
    /// "All copy must pass CopySafety": every string MetricCopy can produce.
    func testEveryStringPassesTheCopyLint() {
        let strings = MetricCopy.allStrings
        XCTAssertGreaterThan(strings.count, 150)
        for text in strings {
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
        }
    }

    /// The lint itself bites: the words the product may never use are caught.
    func testTheLintCatchesBannedWords() {
        for text in ["We diagnose your stride", "This treats overstriding", "Lower your injury risk", "Overstriding causes pain",
                     "Lab-quality angles", "A medical opinion", "A healthy cadence", "Helps prevent injury"] {
            XCTAssertFalse(CopySafety.isClean(text), text)
        }
    }

    func testPlainExplanationForEveryMetric() {
        var seen: Set<String> = []
        for metric in MetricID.allCases {
            let text = MetricCopy.plainExplanation(for: metric)
            XCTAssertGreaterThan(text.count, 20, metric.rawValue)
            XCTAssertTrue(text.hasSuffix("."), metric.rawValue)
            XCTAssertTrue(seen.insert(text).inserted, "\(metric.rawValue) shares its explanation with another metric")
            XCTAssertEqual(MetricCopy.title(for: metric), metric.displayName)
        }
    }

    /// "one line per ConfidenceReason".
    func testOneLinePerConfidenceReason() {
        let lines = ConfidenceReason.allCases.map { MetricCopy.text(for: $0) }
        XCTAssertEqual(Set(lines).count, ConfidenceReason.allCases.count, "every reason has its own line")
        for line in lines {
            XCTAssertFalse(line.contains("\n"))
            XCTAssertTrue(line.hasSuffix("."))
            XCTAssertLessThan(line.count, 110)
        }
        XCTAssertEqual(Set(ComparabilityIssue.allCases.map { MetricCopy.text(for: $0) }).count, ComparabilityIssue.allCases.count)
    }

    /// Labels match DesignSystem's chips word for word.
    func testLabels() {
        XCTAssertEqual(ConfidenceTier.allCases.map { MetricCopy.label(for: $0) }, ["Not reported", "Low confidence", "Medium confidence", "High confidence"])
        XCTAssertEqual(BandStatus.allCases.map { MetricCopy.label(for: $0) },
                       ["Typical for your pace", "Worth watching", "Outside the usual range", "Not measured"])
        XCTAssertEqual(MetricCopy.label(for: .typical, source: .personal), "Typical for you")
        XCTAssertEqual(MetricCopy.label(for: .outside, source: .personal), "Outside your usual range")
        XCTAssertEqual(ComparisonVerdict.allCases.map { MetricCopy.label(for: $0) }, ["Real change", "Within noise", "Not comparable"])
        XCTAssertEqual(MetricCopy.label(for: .notEnoughConfidence), "Not enough to go on")
        XCTAssertEqual(MetricCopy.label(for: .nothingStandsOut), "Nothing stands out")
        XCTAssertEqual(MetricCopy.smallestRealChange, "smallest real change")
        XCTAssertTrue(MetricCopy.explanation(for: .nothingStandsOut).contains("typical for runners at your pace"))
        XCTAssertEqual(EvidenceGrade.allCases.map { MetricCopy.meaning(of: $0) }.count, 3)
    }

    /// S1: '"+5–10 % at the same speed lowers knee and hip load in lab studies" (never a universal 180)'.
    func testCadenceLineAndNoUniversalTarget() {
        XCTAssertEqual(MetricCopy.cadenceEvidence, "+5–10 % at the same speed lowers knee and hip load in lab studies")
        for text in MetricCopy.allStrings {
            XCTAssertFalse(text.contains("180 spm") || text.contains("180 steps"), text)
        }
        XCTAssertFalse(MetricCopy.plainExplanation(for: .cadence).contains("180"))
        XCTAssertTrue(MetricCopy.plainExplanation(for: .cadence).contains("not with one fixed number"))
        XCTAssertFalse(MetricCopy.cadenceNoUniversalTarget.contains("180"))
    }

    /// S9: "No pattern is correct. Never recommend switching."
    func testFootStrikeCopyNeverRecommendsSwitching() {
        XCTAssertTrue(MetricCopy.footStrikeNoCorrectPattern.hasPrefix("No pattern is correct."))
        XCTAssertTrue(MetricCopy.plainExplanation(for: .footStrikeAngle).contains("No pattern is the correct one"))
        let footStrikeStrings = [MetricCopy.footStrikeNoCorrectPattern, MetricCopy.plainExplanation(for: .footStrikeAngle)]
            + FootStrikePattern.allCases.map { MetricCopy.label(for: $0) }
        for text in footStrikeStrings {
            let lowered = text.lowercased()
            for phrase in ["switch", "should", "try landing", "better", "worse", "ideal", "fix"] {
                XCTAssertFalse(lowered.contains(phrase), "\"\(text)\" must not suggest changing the pattern")
            }
        }
        // There is no Focus headline for the foot strike, speed or step length: they can never be a Focus.
        for metric in [MetricID.footStrikeAngle, .speed, .stepLength] {
            for direction in FocusDirection.allCases { XCTAssertNil(MetricCopy.focusHeadline(for: metric, direction: direction)) }
        }
        // Every metric that can be a Focus has a headline in both directions.
        for metric in MetricID.mvpSideMetrics where !metric.isExcludedFromFocus {
            for direction in FocusDirection.allCases { XCTAssertNotNil(MetricCopy.focusHeadline(for: metric, direction: direction), metric.rawValue) }
        }
    }

    /// Contract C2: the "Why no pronation score?" row and the pain banner, verbatim.
    func testPronationRowAndPainBanner() {
        XCTAssertEqual(MetricCopy.pronationRowTitle, "Why no pronation score?")
        XCTAssertEqual(MetricCopy.pronationRowBody,
                       "A phone camera can't measure how your foot rolls reliably enough to put a number on it, and studies don't agree that it should guide shoe choice. We would rather show nothing than guess.")
        XCTAssertEqual(MetricCopy.painBanner,
                       "Formline describes how you move. It can't tell you why something hurts. If pain is new, sharp, or not settling, see a physiotherapist or doctor.")
        // No metric is named after pronation or the rearfoot angle.
        for metric in MetricID.allCases {
            XCTAssertFalse(metric.displayName.lowercased().contains("pronat"), metric.rawValue)
            XCTAssertFalse(MetricCopy.plainExplanation(for: metric).lowercased().contains("pronat"), metric.rawValue)
        }
    }

    func testRefusalAndWarningMessages() {
        let refusals = RefusalReason.allCases.map { MetricCopy.message(for: $0) }
        XCTAssertEqual(Set(refusals).count, RefusalReason.allCases.count)
        let warnings = AnalysisWarning.allCases.map { MetricCopy.message(for: $0) }
        XCTAssertEqual(Set(warnings).count, AnalysisWarning.allCases.count)
        for text in refusals + warnings {
            XCTAssertTrue(text.hasSuffix("."), text)
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
        }
        // A refusal says what to do next.
        XCTAssertTrue(MetricCopy.message(for: .heightMissing).contains("profile"))
        XCTAssertTrue(MetricCopy.message(for: .frameRateTooLow).contains("60 frames per second"))
        XCTAssertFalse(MetricCopy.refusalTitle.isEmpty)
    }

    func testAnnotationText() {
        XCTAssertEqual(MetricCopy.text(for: .estimatePlusMinus(17)), "Estimate ±17 ms")
        XCTAssertEqual(MetricCopy.text(for: .footStrike(.forefoot)), "Forefoot-first landing")
        XCTAssertEqual(MetricCopy.text(for: .ankleFallback), "Measured from the ankle, without heel and toe points")
    }
}
