import Core
import XCTest
@testable import Coaching

final class CueEngineTests: XCTestCase {
    private let engine = CueEngine(flags: Fixture.allFlagsOn)

    private func cue(_ metric: MetricID, _ direction: FocusDirection, metrics: [MetricValue] = [], engine: CueEngine? = nil) -> Cue? {
        (engine ?? self.engine).cue(for: Fixture.focusItem(FocusTarget(metric: metric, direction: direction)), metrics: metrics)
    }

    // MARK: - Coverage

    /// "Cover every Focus-eligible (metric, direction) pair, including the v1.1 metrics."
    func testEveryFocusEligiblePairHasACompleteCue() {
        XCTAssertEqual(FocusCatalog.allTargets.count, 39)
        for target in FocusCatalog.allTargets {
            guard let cue = engine.cue(for: Fixture.focusItem(target)) else {
                XCTFail("no cue for \(target.metric.rawValue) \(target.direction.rawValue)")
                continue
            }
            for part in cue.allStrings {
                XCTAssertGreaterThan(part.count, 15, "\(target.metric.rawValue) \(target.direction.rawValue): \(part)")
                XCTAssertFalse(part.contains("{"), "unfilled token in: \(part)")
            }
            XCTAssertLessThanOrEqual(cue.headline.count, 60, "headline stays short: \(cue.headline)")
            XCTAssertFalse(cue.headline.hasSuffix("."), cue.headline)
        }
    }

    func testDifferentDirectionsGetDifferentCuesForMVPMetrics() {
        for metric in MetricID.mvpSideMetrics where !metric.isExcludedFromFocus {
            XCTAssertNotEqual(cue(metric, .aboveBand)?.headline, cue(metric, .belowBand)?.headline, metric.rawValue)
        }
    }

    /// v1.1 cues exist but are only reachable when the metric's flag is on.
    func testV11CuesAreOnlyReachableWhenTheirFlagIsOn() {
        let shipping = CueEngine(flags: .defaults)
        for target in FocusCatalog.allTargets {
            let cue = shipping.cue(for: Fixture.focusItem(target))
            if target.metric.release == .mvp {
                XCTAssertNotNil(cue, target.metric.rawValue)
            } else {
                XCTAssertNil(cue, "\(target.metric.rawValue) must need its flag")
                guard let flag = target.metric.featureFlag else {
                    XCTFail("\(target.metric.rawValue) is v1.1 but has no flag")
                    continue
                }
                XCTAssertNotNil(CueEngine(flags: FeatureFlags.defaults.setting(flag, to: true)).cue(for: Fixture.focusItem(target)))
            }
        }
    }

    /// S9 foot strike, S11 speed and step length, observation metrics and Watch metrics never get a cue:
    /// no pattern is recommended and nothing is coached from a descriptive number.
    func testMetricsThatAreNeverAFocusGetNoCue() {
        for metric in MetricID.allCases where metric.isExcludedFromFocus {
            XCTAssertNil(cue(metric, .aboveBand), metric.rawValue)
            XCTAssertNil(cue(metric, .belowBand), metric.rawValue)
        }
        XCTAssertNil(cue(.elbowRange, .aboveBand), "arm swing is a Focus only when the range is small")
        XCTAssertNotNil(cue(.elbowRange, .belowBand))
    }

    // MARK: - "why" phrasing

    /// "why" uses the phrasing "associated with" / "typical for runners at your pace".
    func testWhyUsesAssociatedWithAndTypicalForRunnersAtYourPace() {
        for target in FocusCatalog.allTargets {
            let why = engine.cue(for: Fixture.focusItem(target))?.why ?? ""
            XCTAssertTrue(why.contains("associated with"), "\(target.metric.rawValue) \(target.direction.rawValue): \(why)")
            XCTAssertTrue(why.contains("typical for runners at your pace"), "\(target.metric.rawValue) \(target.direction.rawValue): \(why)")
        }
    }

    /// When the value was judged against the runner's own rolling band, the cue says so instead of
    /// claiming a comparison with other runners.
    func testWhyRefersToTheRunnersOwnRangeForAPersonalBand() {
        for target in FocusCatalog.mvpSideTargets {
            let personal = Fixture.metric(target.metric, Fixture.value(outside: target), status: .outside, bandSource: .personal)
            let why = engine.cue(for: Fixture.focusItem(target), metrics: [personal])?.why ?? ""
            XCTAssertTrue(why.contains("usual for you in your recent sessions"), why)
            XCTAssertFalse(why.contains("typical for runners at your pace"), why)
            XCTAssertTrue(why.contains("associated with"), why)
        }
    }

    // MARK: - Cadence

    /// "Cadence below band: give a PERSONAL range computed from the runner's current cadence (+5 % to +10 %, rounded)."
    func testCadenceRangeArithmetic() {
        XCTAssertEqual(CadenceRange(currentCadence: 160)?.lower, 168)
        XCTAssertEqual(CadenceRange(currentCadence: 160)?.upper, 176)
        XCTAssertEqual(CadenceRange(currentCadence: 160)?.text, "168–176")
        // 150 × 1.05 = 157.5 → 158 (half rounds away from zero); 150 × 1.10 = 165.
        XCTAssertEqual(CadenceRange(currentCadence: 150)?.lower, 158)
        XCTAssertEqual(CadenceRange(currentCadence: 150)?.upper, 165)
        // 153.4 × 1.05 = 161.07 → 161; 153.4 × 1.10 = 168.74 → 169.
        XCTAssertEqual(CadenceRange(currentCadence: 153.4)?.text, "161–169")
        for cadence in stride(from: 100.0, through: 260.0, by: 0.5) {
            let range = CadenceRange(currentCadence: cadence)
            XCTAssertEqual(range?.lower, Int((cadence * 1.05).rounded()))
            XCTAssertEqual(range?.upper, Int((cadence * 1.10).rounded()))
        }
        for implausible in [0, 60, 99.9, 260.1, 400, -170, Double.nan, Double.infinity] {
            XCTAssertNil(CadenceRange(currentCadence: implausible), "\(implausible)")
        }
    }

    func testLowCadenceCueQuotesThePersonalRange() {
        for cadence in stride(from: 140.0, through: 185.0, by: 1.0) {
            let metrics = [Fixture.metric(.cadence, cadence, status: .outside)]
            let cue = cue(.cadence, .belowBand, metrics: metrics)
            let expected = "\(Int((cadence * 1.05).rounded()))–\(Int((cadence * 1.10).rounded())) steps per minute"
            XCTAssertTrue(cue?.whatToTry.contains(expected) ?? false, "cadence \(cadence): \(cue?.whatToTry ?? "nil")")
        }
    }

    /// "Never a fixed number", "never a universal 180 spm target" (spec S1; persona Maya "hates fixed 180-spm targets").
    func testThereIsNoFixed180Anywhere() {
        // The range moves with the runner: two cadences never share a target.
        let slow = cue(.cadence, .belowBand, metrics: [Fixture.metric(.cadence, 150)])?.whatToTry
        let quick = cue(.cadence, .belowBand, metrics: [Fixture.metric(.cadence, 172)])?.whatToTry
        XCTAssertNotEqual(slow, quick)
        XCTAssertTrue(slow?.contains("158–165") ?? false)
        XCTAssertTrue(quick?.contains("181–189") ?? false)

        // Unless 180 happens to be an end of the runner's own range, the number never appears.
        for cadence in stride(from: 120.0, through: 200.0, by: 1.0) {
            guard let range = CadenceRange(currentCadence: cadence), range.lower != 180, range.upper != 180 else { continue }
            let cue = cue(.cadence, .belowBand, metrics: [Fixture.metric(.cadence, cadence)])
            for string in cue?.allStrings ?? [] {
                XCTAssertFalse(CoachingCopyLint.mentionsFixedCadence(string), "cadence \(cadence): \(string)")
            }
        }

        // Without the runner's cadence there is no number at all, only a relative change.
        let unknown = cue(.cadence, .belowBand)
        XCTAssertFalse(unknown?.whatToTry.contains("steps per minute") ?? true)
        XCTAssertTrue(unknown?.whatToTry.contains("5 to 10 %") ?? false)

        // No static cue text names 180, for any pair, with or without values.
        for target in FocusCatalog.allTargets where target != FocusTarget(metric: .cadence, direction: .belowBand) {
            for string in engine.cue(for: Fixture.focusItem(target))?.allStrings ?? [] {
                XCTAssertFalse(CoachingCopyLint.mentionsFixedCadence(string), string)
            }
        }
    }

    func testAnImplausibleCadenceFallsBackToARelativeChange() {
        let cue = cue(.cadence, .belowBand, metrics: [Fixture.metric(.cadence, 20)])
        XCTAssertFalse(cue?.whatToTry.contains("steps per minute") ?? true)
    }

    func testHighCadenceCueGivesNoTargetNumber() {
        let cue = cue(.cadence, .aboveBand, metrics: [Fixture.metric(.cadence, 198)])
        XCTAssertEqual(GeneratedSummaryValidator.numbers(in: cue?.whatToTry ?? "x1"), [])
    }

    // MARK: - Details

    func testRearViewCuesNameTheFootOnTheGround() {
        XCTAssertTrue(cue(.pelvicDropLeft, .aboveBand)?.headline.contains("left") ?? false)
        XCTAssertTrue(cue(.pelvicDropRight, .aboveBand)?.headline.contains("right") ?? false)
        XCTAssertTrue(cue(.kneeFrontalAngleLeft, .belowBand)?.whatToTry.contains("left foot") ?? false)
        XCTAssertTrue(cue(.kneeFrontalAngleRight, .aboveBand)?.why.contains("right knee") ?? false)
    }

    func testAnnotationsSharpenTheObservation() {
        let backward = Fixture.metric(.trunkLean, -2, status: .watch, annotations: [.backwardLean])
        XCTAssertTrue(cue(.trunkLean, .belowBand, metrics: [backward])?.why.contains("leans slightly backwards") ?? false)
        XCTAssertFalse(cue(.trunkLean, .belowBand)?.why.contains("backwards") ?? true)

        let crossover = Fixture.metric(.stepWidth, 1, status: .outside, annotations: [.crossover])
        XCTAssertTrue(cue(.stepWidth, .belowBand, metrics: [crossover])?.why.contains("across your midline") ?? false)
    }

    func testCuesForAnAnalysisFollowTheFocusOrder() {
        let targets = [FocusTarget(metric: .footLandingDistance, direction: .aboveBand), FocusTarget(metric: .verticalOscillation, direction: .aboveBand)]
        let cues = engine.cues(for: Fixture.analysis(focusedOn: targets))
        XCTAssertEqual(cues.map(\.headline), ["Land closer to under your hips", "Send your effort forward, not up"])
        XCTAssertEqual(engine.cues(for: Fixture.nothingStandsOut()), [])
        XCTAssertEqual(engine.cues(for: Fixture.notEnoughConfidence()), [])
    }

    func testCuesAreDeterministic() {
        for target in FocusCatalog.allTargets {
            XCTAssertEqual(engine.cue(for: Fixture.focusItem(target)), engine.cue(for: Fixture.focusItem(target)))
        }
    }
}
