import Core
import XCTest
@testable import Coaching

/// Wording that must stay honest when the inputs are less than ideal: unknown speed, a personal band, a Focus
/// that contradicts its own value, and numbers rewritten by a language model.
final class HonestWordingIndependentTests: XCTestCase {
    private let engine = CueEngine(flags: Fixture.allFlagsOn)
    private let composer = SummaryComposer(flags: Fixture.allFlagsOn)

    private func analysis(_ target: FocusTarget, value: MetricValue) -> SessionAnalysis {
        let others = Fixture.typicalSideMetrics().filter { $0.metric != target.metric }
        return Fixture.analysis(metrics: others + [value], focus: FocusSelection(state: .priorities, items: [Fixture.focusItem(target)]))
    }

    // MARK: - Unknown speed

    /// Spec §4: "If speed is unknown, use the 3.3 m/s row and add the `speedUnknown` reason." A value judged
    /// against that default row was NOT compared with runners at the runner's pace, so neither the cue nor the
    /// summary may say "at your pace".
    func testAnUnknownSpeedIsNeverDescribedAsYourPace() {
        let speedAware: [MetricID] = [.cadence, .groundContactTime, .dutyFactor]
        for metric in speedAware {
            for direction in FocusDirection.allCases {
                let target = FocusTarget(metric: metric, direction: direction)
                let marked: [MetricValue] = [
                    Fixture.metric(metric, Fixture.value(outside: target), status: .outside, annotations: [.defaultSpeedBand]),
                    Fixture.metric(metric, Fixture.value(outside: target), status: .outside, reasons: [.speedUnknown]),
                ]
                for value in marked {
                    let label = "\(metric.rawValue) \(direction.rawValue)"
                    let why = engine.cue(for: Fixture.focusItem(target), metrics: [value])?.why ?? ""
                    XCTAssertTrue(why.contains("typical for runners at a moderate pace"), "\(label): \(why)")
                    XCTAssertFalse(why.contains("your pace"), "\(label): \(why)")
                    XCTAssertTrue(why.contains("associated with"), "\(label): \(why)")

                    let summary = composer.resultSummary(for: analysis(target, value: value))
                    XCTAssertTrue(summary.paragraphs[0].contains("the range that is typical for runners at a moderate pace"), summary.paragraphs[0])
                    XCTAssertFalse(summary.allStrings.contains { $0.contains("at your pace") }, "\(label): \(summary.allStrings)")
                }
            }
        }
    }

    /// With a measured speed the standard phrase is used (contract C2).
    func testAKnownSpeedKeepsTheStandardPhrase() {
        let target = FocusTarget(metric: .cadence, direction: .belowBand)
        let value = Fixture.metric(.cadence, 150, status: .outside)
        XCTAssertTrue(engine.cue(for: Fixture.focusItem(target), metrics: [value])?.why.contains("typical for runners at your pace") ?? false)
        XCTAssertTrue(composer.resultSummary(for: analysis(target, value: value)).paragraphs[0].contains("typical for runners at your pace"))
    }

    /// A personal band is the runner's own history, whatever is known about speed.
    func testAPersonalBandWinsOverAnUnknownSpeed() {
        let target = FocusTarget(metric: .groundContactTime, direction: .aboveBand)
        let value = Fixture.metric(.groundContactTime, 300, status: .outside, bandSource: .personal, reasons: [.speedUnknown],
                                   annotations: [.defaultSpeedBand])
        let why = engine.cue(for: Fixture.focusItem(target), metrics: [value])?.why ?? ""
        XCTAssertTrue(why.contains("usual for you in your recent sessions"), why)
        XCTAssertFalse(why.contains("typical for runners"), why)
        XCTAssertTrue(composer.resultSummary(for: analysis(target, value: value)).paragraphs[0].contains("above your own recent range"))
    }

    func testEveryReferenceReadsAsASentenceForEveryPair() {
        XCTAssertEqual(Set(BandReference.allCases.map(\.comparisonPhrase)).count, 3)
        XCTAssertEqual(Set(BandReference.allCases.map(\.rangePhrase)).count, 3)
        for target in FocusCatalog.allTargets {
            guard let template = CueCatalog.template(for: target) else { return XCTFail("no template for \(target.metric.rawValue)") }
            for reference in BandReference.allCases {
                let cue = template.cue(reference: reference, side: CueCatalog.side(for: target.metric))
                XCTAssertTrue(cue.why.contains(reference.comparisonPhrase + "."), "\(target.metric.rawValue): \(cue.why)")
                XCTAssertFalse(cue.allStrings.contains { $0.contains("{") || $0.contains("}") })
                XCTAssertEqual(CopySafety.violations(in: cue.allStrings.joined(separator: " ")), [])
            }
        }
    }

    // MARK: - Low confidence is never coached

    /// Spec §4.1: "Low-confidence values never get a status chip and are never used for the Focus." If a Focus
    /// item arrives whose own value is low-confidence or not reported, nothing is coached from it.
    func testAFocusOnALowConfidenceValueIsNotCoached() throws {
        let target = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
        let unsure: [MetricValue] = [
            Fixture.metric(.footLandingDistance, 31, tier: .low, reasons: [.noFootModel]),
            MetricValue.notReported(.footLandingDistance, reasons: [.fewSteps]),
        ]
        for value in unsure {
            XCTAssertNil(engine.cue(for: Fixture.focusItem(target), metrics: [value]))
            let session = analysis(target, value: value)
            XCTAssertEqual(engine.cues(for: session), [])
            XCTAssertEqual(composer.resultSummary(for: session).headline, "Not enough to go on")
            XCTAssertEqual(composer.shareCard(for: session).focusLine, "Focus: not enough to go on from this clip")
            XCTAssertFalse(composer.shareCard(for: session).metricLines.contains { $0.metric == .footLandingDistance })
            let plan = try PlanGenerator(flags: Fixture.allFlagsOn).plan(for: session, library: Fixture.library(), level: .beginner, date: Fixture.date)
            XCTAssertEqual(plan.kind, .filmAgain)
            XCTAssertTrue(plan.sessions.isEmpty)
        }
        // Medium confidence is enough, and a cue asked for without the session's values is still given.
        let sure = Fixture.metric(.footLandingDistance, 31, tier: .medium, status: .outside)
        XCTAssertNotNil(engine.cue(for: Fixture.focusItem(target), metrics: [sure]))
        XCTAssertNotNil(engine.cue(for: Fixture.focusItem(target)))
    }

    /// When one of two Focus items cannot be coached, the other still is.
    func testTheCoachableFocusSurvivesAnUncoachableOne() throws {
        let overstride = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
        let bounce = FocusTarget(metric: .verticalOscillation, direction: .aboveBand)
        var session = Fixture.analysis(focusedOn: [overstride, bounce])
        session.metrics.removeAll { $0.metric == .footLandingDistance }
        session.metrics.append(Fixture.metric(.footLandingDistance, 31, tier: .low))
        XCTAssertEqual(engine.cues(for: session).map(\.headline), ["Send your effort forward, not up"])
        XCTAssertEqual(composer.resultSummary(for: session).headline, "Focus: Send your effort forward, not up")
        let plan = try PlanGenerator().plan(for: session, library: Fixture.library(), level: .beginner, date: Fixture.date)
        XCTAssertEqual(plan.focus.map(\.item.metric), [.verticalOscillation])
    }

    // MARK: - Generated text may not change a number's sign

    /// "No new numbers": a backward lean of −2.6° rewritten as 2.6° is a different number.
    func testASignIsPartOfTheNumber() {
        XCTAssertEqual(GeneratedSummaryValidator.numbers(in: "Trunk lean: −2.6°, below the range."), ["−2.6"])
        XCTAssertEqual(GeneratedSummaryValidator.numbers(in: "-3 and (-4,5) but 163-170, 163–170, re-film in 3 weeks, S7"), ["−3", "−4.5", "163", "170", "163", "170", "3", "7"])
        XCTAssertEqual(GeneratedSummaryValidator.numbers(in: "+14 ms"), ["14"])

        let source = ["Trunk lean: −2.6°, below the range that is typical for runners at your pace."]
        let validator = GeneratedSummaryValidator()
        XCTAssertEqual(validator.rejections(for: "Your trunk leans 2.6° forward.", groundedIn: source), [.inventedNumber])
        XCTAssertEqual(validator.rejections(for: "Your trunk lean is −2.6°, a slight backward lean.", groundedIn: source), [])
        XCTAssertEqual(validator.rejections(for: "Your trunk lean is -2.6°.", groundedIn: source), [], "an ASCII hyphen is read as the same sign")
    }

    /// The templated summary for a backward lean carries the sign the validator then insists on.
    func testABackwardLeanSummaryKeepsItsMinusSign() {
        let target = FocusTarget(metric: .trunkLean, direction: .belowBand)
        let value = Fixture.metric(.trunkLean, -2.6, status: .watch, annotations: [.backwardLean])
        let summary = composer.resultSummary(for: analysis(target, value: value))
        XCTAssertTrue(summary.paragraphs[0].hasPrefix("Trunk lean: −2.6°, below"), summary.paragraphs[0])
        let prompt = SummaryPrompt(templated: summary)
        XCTAssertNil(prompt.merging("Your trunk leans 2.6° as you run (high confidence). Try a slight lean from the ankles."))
        XCTAssertNotNil(prompt.merging("Your trunk lean is −2.6°, slightly backwards (high confidence). Try a slight lean from the ankles."))
    }

    // MARK: - Generated text may not drop or invent a confidence tier

    /// Spec: "Every number carries a confidence tier." A rewrite keeps the tiers the templated text states,
    /// no more and no fewer.
    func testARewriteMustStateTheSameConfidence() {
        let target = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
        let value = Fixture.metric(.footLandingDistance, 31, tier: .medium, status: .outside)
        let templated = composer.resultSummary(for: analysis(target, value: value))
        XCTAssertTrue(templated.paragraphs[0].hasSuffix("Medium confidence."))
        XCTAssertEqual(GeneratedSummaryValidator.confidenceStatements(in: templated.paragraphs[0]), ["medium confidence"])

        let validator = GeneratedSummaryValidator()
        let kept = "Your foot lands 31% leg length ahead of your hips. That is a medium confidence measurement."
        let dropped = "Your foot lands 31% leg length ahead of your hips."
        let inflated = "Your foot lands 31% leg length ahead of your hips, measured with high confidence."
        XCTAssertEqual(validator.rejections(for: kept, groundedIn: templated.allStrings), [])
        XCTAssertEqual(validator.rejections(for: dropped, groundedIn: templated.allStrings), [.changedConfidence])
        XCTAssertEqual(validator.rejections(for: inflated, groundedIn: templated.allStrings), [.changedConfidence])
        XCTAssertNil(SummaryPrompt(templated: templated).merging(dropped), "the templated summary is used instead")
        XCTAssertTrue(SummaryPrompt.instructions.contains("Keep each confidence statement"))

        // A summary that states no tier (nothing stands out) asks for none.
        let plain = composer.resultSummary(for: Fixture.nothingStandsOut())
        XCTAssertEqual(plain.allStrings.flatMap(GeneratedSummaryValidator.confidenceStatements(in:)), [])
        XCTAssertEqual(validator.rejections(for: "Nothing stands out in this clip. Film again in a few weeks.", groundedIn: plain.allStrings), [])
    }
}
