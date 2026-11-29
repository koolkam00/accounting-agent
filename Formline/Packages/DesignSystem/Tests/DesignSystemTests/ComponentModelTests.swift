import Core
import XCTest
@testable import DesignSystem

final class ComponentModelTests: XCTestCase {
    private let spm = UnitText(metric: .cadence)

    // MARK: MetricRowModel

    func testMetricRowReadsValueIntervalConfidenceAndStatus() {
        let interval = IntervalTextModel.plusMinus(3, unit: spm)
        let row = MetricRowModel(name: "Cadence", value: 172, unit: spm, confidence: .high, status: .typical, interval: interval)
        XCTAssertEqual(row.accessibilityLabel, "Cadence")
        XCTAssertEqual(row.accessibilityValue,
                       "172 steps per minute, plus or minus 3 steps per minute, High confidence, Typical for your pace")
        XCTAssertEqual(row.displayedValueText, "172")
        XCTAssertEqual(row.displayedUnitText, "spm")
        XCTAssertEqual(row.displayedStatus, .typical)
        XCTAssertEqual(row.displayedConfidence, .high)
    }

    /// Contract B3: "A MetricValue with confidence.tier == .notReported has value == nil" – the row shows a dash.
    func testNotReportedRowShowsADashAndNoChipEvenIfANumberIsPassed() {
        let row = MetricRowModel(name: "Foot strike", value: 4, unit: UnitText(metric: .footStrikeAngle),
                                 confidence: .notReported, status: .typical, interval: .plusMinus(1, unit: spm))
        XCTAssertFalse(row.isReported)
        XCTAssertEqual(row.displayedValueText, NumberText.placeholder)
        XCTAssertEqual(row.displayedUnitText, "")
        XCTAssertNil(row.displayedStatus)
        XCTAssertNil(row.displayedInterval)
        XCTAssertEqual(row.accessibilityValue, "Not reported: not enough to go on")
    }

    func testMissingValueIsShownAsNotReportedWhateverTheTier() {
        let row = MetricRowModel(name: "Cadence", value: nil, unit: spm, confidence: .high, status: .typical)
        XCTAssertEqual(row.displayedValueText, NumberText.placeholder)
        XCTAssertEqual(row.displayedConfidence, .notReported)
        XCTAssertNil(row.displayedStatus)
    }

    /// §4.1: "Low-confidence values never get a status chip".
    func testLowConfidenceRowKeepsItsValueButNeverGetsAStatusChip() {
        let row = MetricRowModel(name: "Ground contact time", value: 240, unit: UnitText(metric: .groundContactTime),
                                 confidence: .low, status: .outside)
        XCTAssertEqual(row.displayedValueText, "240")
        XCTAssertNil(row.displayedStatus)
        XCTAssertEqual(row.accessibilityValue, "240 milliseconds, Low confidence")
    }

    /// Honesty: a row never reads "±0". An interval with no width is dropped from the row and from VoiceOver.
    func testRowHidesAnIntervalWithNothingToShow() {
        let zero = MetricRowModel(name: "Cadence", value: 172, unit: spm, confidence: .high, status: .typical,
                                  interval: .plusMinus(interval95: ValueInterval(lower: 172, upper: 172), unit: spm))
        XCTAssertNil(zero.displayedInterval)
        XCTAssertEqual(zero.accessibilityValue, "172 steps per minute, High confidence, Typical for your pace")
        let real = MetricRowModel(name: "Cadence", value: 172, unit: spm, confidence: .high, interval: .plusMinus(3, unit: spm))
        XCTAssertEqual(real.displayedInterval, .plusMinus(3, unit: spm))
    }

    /// "8°" and "18% leg length" are written closed up; "172 spm" keeps its space (as Core's UnitFormat does).
    func testRowKnowsWhichUnitsAttachToTheNumber() {
        func row(_ metric: MetricID, tier: ConfidenceTier = .high) -> MetricRowModel {
            MetricRowModel(name: metric.displayName, value: 8, unit: UnitText(metric: metric), confidence: tier)
        }
        for metric in MetricID.allCases {
            XCTAssertEqual(row(metric).attachesUnitToValue, !metric.unit.separatesSymbolWithSpace, metric.rawValue)
        }
        XCTAssertFalse(row(.trunkLean, tier: .notReported).attachesUnitToValue, "no unit is drawn beside a dash")
        XCTAssertFalse(MetricRowModel(name: "Foot strike", valueText: "Midfoot", unitText: "", confidence: .medium).attachesUnitToValue)
    }

    func testNotMeasuredStatusNeverGetsAChip() {
        let row = MetricRowModel(name: "Speed", value: 3.3, unit: UnitText(metric: .speed), fractionDigits: 1,
                                 confidence: .high, status: .notMeasured)
        XCTAssertNil(row.displayedStatus)
        XCTAssertEqual(row.accessibilityValue, "3.3 metres per second, High confidence")
    }

    func testMetricRowWithPreformattedTextFallsBackToDisplayedTextForSpeech() {
        let row = MetricRowModel(name: "Foot strike", valueText: "Midfoot", unitText: "", confidence: .medium)
        XCTAssertEqual(row.accessibilityValue, "Midfoot, Medium confidence")
        let pace = MetricRowModel(name: "Pace", valueText: "4:15", unitText: "/km", spokenValue: "4 minutes 15 per kilometre",
                                  confidence: .high, status: .watch, bandSource: .personal)
        XCTAssertEqual(pace.accessibilityValue, "4 minutes 15 per kilometre, High confidence, Worth watching")
    }

    // MARK: FocusCardModel

    func testFocusCardSpeechCoversEyebrowTitleStatusAndMessage() {
        let model = FocusCardModel(title: "Foot landing distance", message: "Your foot lands well ahead of your hips.",
                                   status: .outside, confidence: .medium)
        XCTAssertEqual(model.accessibilityLabel, "Your Focus: Foot landing distance")
        XCTAssertEqual(model.accessibilityValue,
                       "Outside the usual range. Medium confidence. Your foot lands well ahead of your hips.")
        XCTAssertEqual(model.statusStyle, .band(.outside))
    }

    func testFocusCardWithoutStatusHasNoChip() {
        XCTAssertFalse(FocusCardModel(title: "Cadence", message: "m").hasBadges)
        XCTAssertFalse(FocusCardModel(title: "Cadence", message: "m", status: .notMeasured).hasBadges)
        XCTAssertTrue(FocusCardModel(title: "Cadence", message: "m", status: .watch).hasBadges)
        XCTAssertTrue(FocusCardModel(title: "Cadence", message: "m", confidence: .medium).hasBadges)
        XCTAssertNil(FocusCardModel(title: "Cadence", message: "m").statusStyle)
        XCTAssertNil(FocusCardModel(title: "Cadence", message: "m", status: .notMeasured).statusStyle)
        XCTAssertEqual(FocusCardModel(eyebrow: "", title: "Cadence", message: "m").accessibilityLabel, "Cadence")
    }

    // MARK: StageProgressModel

    func testStageStepsFollowPipelineOrder() {
        let model = StageProgressModel(stage: .detectingSteps, fraction: 0.55)
        XCTAssertEqual(model.steps.map(\.stage), AnalysisStage.allCases)
        XCTAssertEqual(model.steps.map(\.state), [.done, .done, .done, .current, .upcoming, .upcoming, .upcoming])
        XCTAssertEqual(model.accessibilityLabel, "Analysis progress")
        XCTAssertEqual(model.accessibilityValue, "Step 4 of 7, Finding your steps, 55 percent")
        XCTAssertEqual(model.steps[3].accessibilityLabel, "Finding your steps, in progress")
    }

    func testStageProgressClampsItsFraction() {
        XCTAssertEqual(StageProgressModel(stage: .saving, fraction: 3).percent, 100)
        XCTAssertEqual(StageProgressModel(stage: .readingFrames, fraction: -1).percent, 0)
        XCTAssertEqual(StageProgressModel(stage: .readingFrames, fraction: .nan).percent, 0)
        XCTAssertEqual(StageProgressModel(AnalysisProgress(stage: .measuring, fraction: 0.5)).currentStage, .measuring)
    }

    func testEveryStageHasADistinctTitleAndEveryStateADistinctSymbolAndSpokenLabel() {
        let titles = AnalysisStage.allCases.map(StageProgressModel.title(for:))
        XCTAssertEqual(Set(titles).count, titles.count)
        XCTAssertTrue(titles.allSatisfy { !$0.isEmpty })
        let states = StageProgressModel.StepState.allCases
        XCTAssertEqual(Set(states.map(\.symbol)).count, states.count)
        XCTAssertEqual(Set(states.map(\.spokenLabel)).count, states.count)
    }

    // MARK: Banners

    /// Contract C2 pain banner, word for word.
    func testPainBannerCopyMatchesTheContract() {
        XCTAssertEqual(BannerCopy.pain,
                       "Formline describes how you move. It can't tell you why something hurts. If pain is new, sharp, or not settling, see a physiotherapist or doctor.")
    }

    func testBannerSpeechStartsWithItsKind() {
        XCTAssertEqual(BannerCopy.accessibilityLabel(kind: .caution, title: "About pain", message: "See a physio."),
                       "Important. About pain. See a physio.")
        XCTAssertEqual(BannerCopy.accessibilityLabel(kind: .info, title: nil, message: "Stays on this iPhone"),
                       "Note. Stays on this iPhone.")
        XCTAssertNotEqual(BannerKind.info.symbol, BannerKind.caution.symbol)
        XCTAssertNotEqual(BannerKind.info.spokenPrefix, BannerKind.caution.spokenPrefix)
    }
}
