import Core
import XCTest
@testable import Coaching

final class SummaryComposerTests: XCTestCase {
    private let composer = SummaryComposer(flags: Fixture.allFlagsOn)
    private let overstride = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
    private let bounce = FocusTarget(metric: .verticalOscillation, direction: .aboveBand)
    private let lowCadence = FocusTarget(metric: .cadence, direction: .belowBand)

    /// Every kind of session the composer can be asked about.
    static func sweep() -> [SessionAnalysis] {
        var analyses: [SessionAnalysis] = []
        for target in FocusCatalog.allTargets {
            for tier in [ConfidenceTier.high, .medium] {
                for source in [BandSource.population, .personal] {
                    analyses.append(Fixture.analysis(focusedOn: [target], tier: tier, bandSource: source))
                }
            }
        }
        for pair in Fixture.targetPairs {
            analyses.append(Fixture.analysis(focusedOn: pair, warnings: AnalysisWarning.allCases, reasons: ConfidenceReason.allCases))
        }
        // Low cadence first, with a second Focus and every caveat: the case with the most numbers.
        for other in FocusCatalog.mvpSideTargets where other.metric != .cadence {
            let low = FocusTarget(metric: .cadence, direction: .belowBand)
            analyses.append(Fixture.analysis(focusedOn: [low, other], warnings: AnalysisWarning.allCases, reasons: ConfidenceReason.allCases))
            analyses.append(Fixture.analysis(focusedOn: [other, low], reasons: [.contactTimeEstimate, .lowFps]))
        }
        analyses.append(Fixture.nothingStandsOut())
        analyses.append(Fixture.nothingStandsOut(warnings: AnalysisWarning.allCases))
        analyses.append(Fixture.notEnoughConfidence())
        analyses.append(Fixture.notEnoughConfidence(reasons: ConfidenceReason.allCases, warnings: AnalysisWarning.allCases))
        for reason in ConfidenceReason.allCases { analyses.append(Fixture.notEnoughConfidence(reasons: [reason])) }
        return analyses
    }

    // MARK: - Leads with the Focus

    func testLeadsWithTheFocus() {
        let summary = composer.resultSummary(for: Fixture.analysis(focusedOn: [overstride], tier: .medium))
        XCTAssertEqual(summary.headline, "Focus: Land closer to under your hips")
        XCTAssertEqual(summary.paragraphs.first,
                       "Foot landing distance: 31% leg length, above the range that is typical for runners at your pace. Medium confidence.")
        XCTAssertTrue(summary.paragraphs[1].hasPrefix("What to try: "))
        XCTAssertEqual(summary.paragraphs.last, "Give it three weeks, then film again the same way to see whether the change is real.")
        XCTAssertEqual(summary.caveats, [])
    }

    func testEveryFocusSummaryLeadsWithItsCue() {
        let engine = CueEngine(flags: Fixture.allFlagsOn)
        for target in FocusCatalog.allTargets {
            let analysis = Fixture.analysis(focusedOn: [target])
            let headline = engine.cue(for: Fixture.focusItem(target), in: analysis)?.headline ?? "?"
            let summary = composer.resultSummary(for: analysis)
            XCTAssertEqual(summary.headline, "Focus: " + headline)
            XCTAssertTrue(summary.paragraphs[0].hasPrefix(target.metric.displayName + ": "), summary.paragraphs[0])
            XCTAssertTrue(summary.paragraphs[0].contains(target.direction == .aboveBand ? "above" : "below"))
        }
    }

    func testASecondFocusIsMentionedAfterTheFirst() {
        let summary = composer.resultSummary(for: Fixture.analysis(focusedOn: [overstride, bounce]))
        XCTAssertEqual(summary.headline, "Focus: Land closer to under your hips")
        XCTAssertEqual(summary.paragraphs.count, 4)
        XCTAssertTrue(summary.paragraphs[2].hasPrefix("Also worth a look: Bounce: 11.6 cm, above"))
        XCTAssertTrue(summary.paragraphs[2].hasSuffix("The cue: Send your effort forward, not up."))
    }

    func testAPersonalBandIsDescribedAsTheRunnersOwnRange() {
        let summary = composer.resultSummary(for: Fixture.analysis(focusedOn: [overstride], bandSource: .personal))
        XCTAssertTrue(summary.paragraphs[0].contains("above your own recent range"))
        XCTAssertFalse(summary.paragraphs[0].contains("typical for runners at your pace"))
    }

    func testLowCadenceSummaryQuotesThePersonalRangeNotAFixedNumber() {
        let analysis = Fixture.analysis(focusedOn: [lowCadence])
        let summary = composer.resultSummary(for: analysis)
        // Fixture cadence: 162 − 0.4 × 18 = 154.8 → 163–170.
        XCTAssertTrue(summary.paragraphs[0].hasPrefix("Cadence: 155 spm, below"))
        XCTAssertTrue(summary.paragraphs[1].contains("163–170 steps per minute"))
        XCTAssertFalse(summary.allStrings.contains { CoachingCopyLint.mentionsFixedCadence($0) })
    }

    // MARK: - Other Focus states

    func testNothingStandsOut() {
        let summary = composer.resultSummary(for: Fixture.nothingStandsOut())
        XCTAssertEqual(summary.headline, "Nothing stands out")
        XCTAssertEqual(summary.paragraphs[1], "For reference: Cadence 172 spm, Ground contact time 240 ms, Bounce 8.1 cm.")
        XCTAssertEqual(summary.paragraphs.count, 3)
        XCTAssertEqual(summary.caveats, [])
    }

    func testNotEnoughConfidenceSaysSoAndSuggestsHowToFilmAgain() {
        let summary = composer.resultSummary(for: Fixture.notEnoughConfidence(reasons: [.poorPerpendicularity, .fewSteps]))
        XCTAssertEqual(summary.headline, "Not enough to go on")
        XCTAssertTrue(summary.paragraphs[0].contains("would rather show nothing than guess"))
        XCTAssertTrue(summary.paragraphs[1].hasPrefix("For the next clip: "))
        XCTAssertTrue(summary.paragraphs[1].contains("square to your path"))
        XCTAssertEqual(summary.caveats, [CaveatKind.fewSteps.text, CaveatKind.cameraAngle.text])
    }

    /// A Focus on a metric whose flag is off cannot be explained, so nothing is guessed.
    func testAFocusThisBuildCannotExplainIsNotGuessedAt() {
        let analysis = Fixture.analysis(focusedOn: [FocusTarget(metric: .pelvicDropLeft, direction: .aboveBand)])
        XCTAssertEqual(SummaryComposer(flags: .defaults).resultSummary(for: analysis).headline, "Not enough to go on")
        XCTAssertTrue(composer.resultSummary(for: analysis).headline.hasPrefix("Focus: Keep your hips level"))
    }

    // MARK: - Caveats

    /// "States confidence caveats from AnalysisWarning/ConfidenceReason."
    func testCaveatsComeFromWarningsAndConfidenceReasons() {
        let analysis = Fixture.analysis(focusedOn: [overstride], tier: .medium, warnings: [.footModelUnavailable, .importedClip],
                                        reasons: [.noFootModel, .poorPerpendicularity, .importedClip])
        let summary = composer.resultSummary(for: analysis)
        XCTAssertEqual(summary.caveats, [CaveatKind.imported.text, CaveatKind.footPointsMissing.text, CaveatKind.cameraAngle.text],
                       "warnings first, then reasons, and the same caveat is never shown twice")
    }

    func testEveryWarningAndReasonHasACaveat() {
        for warning in AnalysisWarning.allCases {
            let summary = composer.resultSummary(for: Fixture.nothingStandsOut(warnings: [warning]))
            XCTAssertEqual(summary.caveats, [CaveatKind(warning).text], warning.rawValue)
        }
        for reason in ConfidenceReason.allCases {
            let summary = composer.resultSummary(for: Fixture.analysis(focusedOn: [overstride], tier: .medium, reasons: [reason]))
            XCTAssertEqual(summary.caveats, [CaveatKind(reason).text], reason.rawValue)
        }
        XCTAssertEqual(Set(CaveatKind.allCases.map(\.text)).count, CaveatKind.allCases.count)
    }

    func testCaveatsAreCappedAndRankedByHowManyMetricsCarryThem() {
        let all = composer.resultSummary(for: Fixture.analysis(focusedOn: [overstride, bounce], warnings: AnalysisWarning.allCases, reasons: ConfidenceReason.allCases))
        XCTAssertEqual(all.caveats.count, SummaryComposer.maximumCaveats)

        var metrics = Fixture.typicalSideMetrics()
        metrics[0].confidence.reasons = [.unsteadyCamera]
        metrics[1].confidence.reasons = [.runnerTooSmall, .unsteadyCamera]
        metrics[2].confidence.reasons = [.runnerTooSmall, .unsteadyCamera, .looseClothingHip]
        let summary = composer.resultSummary(for: Fixture.analysis(metrics: metrics, focus: FocusSelection(state: .nothingStandsOut)))
        XCTAssertEqual(summary.caveats, [CaveatKind.cameraMoved.text, CaveatKind.runnerSmall.text, CaveatKind.clothing.text])
    }

    // MARK: - Hard rules over a sweep of inputs

    /// "Never lists more than a handful of numbers."
    func testNeverMoreThanAHandfulOfNumbers() {
        XCTAssertEqual(SummaryComposer.maximumNumbers, 5)
        for analysis in Self.sweep() {
            let summary = composer.resultSummary(for: analysis)
            let numbers = summary.allStrings.flatMap(GeneratedSummaryValidator.numbers(in:))
            XCTAssertLessThanOrEqual(numbers.count, SummaryComposer.maximumNumbers, summary.allStrings.joined(separator: " | "))
        }
    }

    /// "Never a score": no 0–100 style score, rating or grade in any summary.
    func testSummariesNeverContainAScore() {
        for analysis in Self.sweep() {
            for string in composer.resultSummary(for: analysis).allStrings + composer.shareCard(for: analysis).allStrings {
                XCTAssertFalse(Lint.looksLikeScore(string), string)
            }
        }
        // The check itself recognises the usual spellings.
        for scored in ["Form score: 82", "You got 82/100", "82 out of 100", "Rating: good", "That is 74 points", "Grade B"] {
            XCTAssertTrue(Lint.looksLikeScore(scored), scored)
        }
        XCTAssertFalse(Lint.looksLikeScore("Bounce per step: 8.4%, above the range"))
    }

    func testSummariesAreDeterministicAndNeverEmpty() {
        for analysis in Self.sweep() {
            let summary = composer.resultSummary(for: analysis)
            XCTAssertEqual(summary, composer.resultSummary(for: analysis))
            XCTAssertFalse(summary.headline.isEmpty)
            XCTAssertGreaterThanOrEqual(summary.paragraphs.count, 2)
            XCTAssertTrue(summary.allStrings.allSatisfy { !$0.isEmpty && !$0.contains("{") })
        }
    }

    // MARK: - Number formatting

    /// Contract B6: Core owns number formatting. Summary numbers use Core's decimals and symbols, so they read
    /// exactly like the results screen.
    func testStandardMetricTextFormatsValuesInCanonicalUnits() {
        let text = StandardMetricText()
        XCTAssertEqual(text.valueText(171.6, for: .cadence), "172 spm")
        XCTAssertEqual(text.valueText(30.6, for: .footLandingDistance), "31% leg length")
        XCTAssertEqual(text.valueText(12.44, for: .shankAngleAtIC), "12.4°")
        XCTAssertEqual(text.valueText(-2.6, for: .trunkLean), "−2.6°")
        XCTAssertEqual(text.valueText(-0.02, for: .trunkLean), "0.0°", "a value that rounds to zero has no sign")
        XCTAssertEqual(text.valueText(8.44, for: .verticalOscillation), "8.4 cm")
        XCTAssertEqual(text.valueText(8.06, for: .verticalRatio), "8.1%")
        XCTAssertEqual(text.valueText(241.4, for: .groundContactTime), "241 ms")
        XCTAssertEqual(text.valueText(3.347, for: .speed), "3.35 m/s")
        XCTAssertEqual(text.valueText(114.63, for: .stepLength), "114.6 cm")
        XCTAssertEqual(text.valueText(.nan, for: .cadence), "– spm")
    }

    func testStandardMetricTextFormatsChangesAndSizes() {
        let text = StandardMetricText()
        XCTAssertEqual(text.deltaText(14, for: .groundContactTime), "+14 ms")
        XCTAssertEqual(text.deltaText(-4.2, for: .footLandingDistance), "−4% leg length")
        XCTAssertEqual(text.deltaText(0.04, for: .verticalOscillation), "0.0 cm")
        XCTAssertEqual(text.deltaText(-0.8, for: .verticalOscillation), "−0.8 cm")
        XCTAssertEqual(text.magnitudeText(3, for: .cadence), "3 spm")
        XCTAssertEqual(text.magnitudeText(2.5, for: .shankAngleAtIC), "2.5°")
        XCTAssertEqual(text.magnitudeText(-0.8, for: .verticalOscillation), "0.8 cm", "a size is never signed")
        XCTAssertEqual(text.confidenceLabel(for: .high), "High confidence")
        XCTAssertEqual(text.confidenceLabel(for: .notReported), "Not reported")
        XCTAssertEqual(text.name(for: .verticalOscillation), "Bounce")
    }

    /// §4.1: "A setting switches to the included angle (180° = straight)"; lengths follow the unit system.
    func testStandardMetricTextFollowsDisplayPreferences() {
        let text = StandardMetricText(preferences: DisplayPreferences(units: .imperial, angleConvention: .included))
        XCTAssertEqual(text.valueText(20, for: .kneeFlexionAtIC), "160.0°")
        XCTAssertEqual(text.deltaText(5, for: .kneeFlexionAtIC), "−5.0°", "more flexion is a smaller included angle")
        XCTAssertEqual(text.magnitudeText(3, for: .kneeFlexionAtIC), "3.0°")
        XCTAssertEqual(text.valueText(7, for: .trunkLean), "7.0°", "the convention applies to joint angles only")
        XCTAssertEqual(text.valueText(10.16, for: .verticalOscillation), "4.0 in")
        XCTAssertEqual(text.magnitudeText(0.8, for: .verticalOscillation), "0.3 in")
        XCTAssertEqual(text.valueText(172, for: .cadence), "172 spm")
    }
}
