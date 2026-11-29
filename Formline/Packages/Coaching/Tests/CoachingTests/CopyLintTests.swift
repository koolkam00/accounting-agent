import Core
import FormlineResources
import XCTest
@testable import Coaching

/// Contract A.11: user-facing strings never contain the banned words, never promise anything about injuries,
/// never name a "correct" foot strike, never set a universal 180 spm target, and never show a score.
final class CopyLintTests: XCTestCase {
    /// Every string value anywhere in a JSON document (keys are not copy).
    private func strings(in json: Any) -> [String] {
        switch json {
        case let text as String: [text]
        case let array as [Any]: array.flatMap(strings(in:))
        case let object as [String: Any]: object.values.flatMap(strings(in:))
        default: []
        }
    }

    private func assertClean(_ strings: [String], _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(strings.isEmpty, "\(context): nothing was linted", file: file, line: line)
        let problems = Lint.problems(in: strings)
        XCTAssertTrue(problems.isEmpty, "\(context): \(problems.prefix(5))", file: file, line: line)
    }

    // MARK: - drills.json

    func testEveryStringInDrillsJSONPassesTheCopyRules() throws {
        let json = try JSONSerialization.jsonObject(with: FormlineResources.data(for: .drills))
        let all = strings(in: json)
        XCTAssertGreaterThan(all.count, 60 * 10)
        assertClean(all, "drills.json")
        for string in all {
            XCTAssertTrue(CopySafety.isClean(string), string)
            XCTAssertFalse(CoachingCopyLint.mentionsFixedCadence(string), "no fixed 180 in drills: \(string)")
        }
    }

    func testEveryDecodedDrillStringPassesTheCopyRules() throws {
        for drill in try Fixture.library().allDrills {
            assertClean(drill.userFacingStrings, drill.id)
        }
        assertClean(DrillCategory.allCases.map(\.displayName) + DrillLevel.allCases.map(\.displayName), "labels")
    }

    /// No drill promises an outcome or says how a foot should land.
    func testDrillsMakeNoPromisesAndRecommendNoFootStrike() throws {
        let banned = [#"\binjur"#, #"\bpain\b"#, #"\bfoot[\s-]*strike"#, #"\b(heel|forefoot|midfoot|rear[\s-]?foot)[\s-]*strik"#,
                      #"\b(correct|proper|perfect|ideal)\b"#, #"\b(will|guaranteed to) (fix|stop|protect|improve)\b"#,
                      #"\bprotect"#, #"\bsafer\b"#, #"pro[-]?nat"#, #"\b180\b"#, #"\bspm\b"#]
        for drill in try Fixture.library().allDrills {
            for string in drill.userFacingStrings {
                for pattern in banned {
                    XCTAssertEqual(Lint.count(of: pattern, in: string), 0, "\(drill.id): “\(string)” matches \(pattern)")
                }
            }
        }
    }

    // MARK: - Cues

    func testEveryCueStringPassesTheCopyRules() {
        let engine = CueEngine(flags: Fixture.allFlagsOn)
        var linted = 0
        for target in FocusCatalog.allTargets {
            for source in [BandSource.population, .personal] {
                let value = Fixture.metric(target.metric, Fixture.value(outside: target), status: .outside, bandSource: source,
                                           annotations: [.backwardLean, .crossover, .flaggedOverstride, .reaching, .stiffLanding])
                for metrics in [[], [value]] {
                    guard let cue = engine.cue(for: Fixture.focusItem(target), metrics: metrics) else {
                        XCTFail("no cue for \(target.metric.rawValue)")
                        continue
                    }
                    assertClean(cue.allStrings, "\(target.metric.rawValue) \(target.direction.rawValue)")
                    linted += 1
                }
            }
        }
        XCTAssertEqual(linted, 39 * 4)
        for cadence in stride(from: 100.0, through: 260.0, by: 1.0) {
            let cue = engine.cue(for: Fixture.focusItem(FocusTarget(metric: .cadence, direction: .belowBand)),
                                 metrics: [Fixture.metric(.cadence, cadence)])
            assertClean(cue?.allStrings ?? [], "cadence \(cadence)")
        }
    }

    // MARK: - Plans

    func testEveryPlanStringPassesTheCopyRules() throws {
        let library = try Fixture.library()
        let generator = PlanGenerator(flags: Fixture.allFlagsOn)
        var plans: [CoachingPlan] = []
        for level in DrillLevel.allCases {
            for targets in FocusCatalog.allTargets.map({ [$0] }) + Fixture.targetPairs {
                let analysis = Fixture.analysis(focusedOn: targets)
                plans.append(generator.plan(for: analysis, library: library, level: level, date: Fixture.date))
            }
            plans.append(generator.plan(for: FocusSelection(state: .nothingStandsOut), library: library, level: level, date: Fixture.date))
            plans.append(generator.plan(for: FocusSelection(state: .notEnoughConfidence), library: library, level: level, date: Fixture.date,
                                        confidenceReasons: ConfidenceReason.allCases))
        }
        for conditions in [nil, RefilmConditions(view: .side, environment: .outdoor, nearSide: .right), RefilmConditions(view: .rear, environment: .treadmill)] {
            plans.append(generator.plan(for: FocusSelection(state: .nothingStandsOut), library: library, level: .beginner,
                                        date: Fixture.date, conditions: conditions))
        }
        XCTAssertGreaterThan(plans.count, 150)
        XCTAssertEqual(Set(plans.map(\.kind)), Set(PlanKind.allCases))
        // Plans repeat the same drill and cue text many times over; lint each distinct string once.
        let distinct = Set(plans.flatMap(\.allStrings))
        XCTAssertGreaterThan(distinct.count, 400)
        assertClean(Array(distinct), "plans")
        XCTAssertTrue(distinct.allSatisfy { !Lint.looksLikeScore($0) })
    }

    func testEveryFilmingTipPassesTheCopyRules() {
        assertClean(FilmingGuidance.basics + ConfidenceReason.allCases.compactMap(FilmingGuidance.tip(for:)), "filming tips")
        for reason in ConfidenceReason.allCases {
            assertClean(FilmingGuidance.tips(for: [reason], limit: 10), reason.rawValue)
        }
        XCTAssertEqual(FilmingGuidance.tips(for: [], limit: 0), [])
        XCTAssertEqual(FilmingGuidance.tips(for: ConfidenceReason.allCases, limit: 3).count, 3)
        XCTAssertEqual(Set(FilmingGuidance.tips(for: ConfidenceReason.allCases, limit: 99)).count,
                       FilmingGuidance.tips(for: ConfidenceReason.allCases, limit: 99).count, "no tip twice")
    }

    // MARK: - Summaries and share cards

    func testEveryResultSummaryAndShareCardStringPassesTheCopyRules() {
        var distinct = Set<String>()
        for preferences in [DisplayPreferences(), DisplayPreferences(units: .imperial, angleConvention: .included)] {
            let composer = SummaryComposer(text: StandardMetricText(preferences: preferences), flags: Fixture.allFlagsOn)
            for analysis in SummaryComposerTests.sweep() {
                distinct.formUnion(composer.resultSummary(for: analysis).allStrings)
                distinct.formUnion(composer.shareCard(for: analysis).allStrings)
            }
        }
        XCTAssertGreaterThan(distinct.count, 200)
        assertClean(Array(distinct), "result summaries and share cards")
    }

    func testEveryCaveatPassesTheCopyRules() {
        assertClean(CaveatKind.allCases.map(\.text), "caveats")
        assertClean(ComparabilityIssue.allCases.map(CaveatCopy.text(for:)), "comparability issues")
    }

    func testEveryComparisonSummaryStringPassesTheCopyRules() {
        let composer = SummaryComposer(flags: Fixture.allFlagsOn)
        let metrics = MetricID.allCases.filter { $0.source != .watch }
        var comparisons: [SessionComparison] = [
            Fixture.comparison([], blockers: ComparabilityIssue.allCases),
            Fixture.comparison([], cautions: ComparabilityIssue.allCases),
            Fixture.comparison(metrics.map { MetricComparison(metric: $0, before: nil, after: nil, delta: nil, minimumDetectableChange: nil, verdict: nil) }),
        ]
        for verdict in [ComparisonVerdict.realChange, .withinNoise] {
            comparisons.append(Fixture.comparison(metrics.map { Fixture.change($0, before: 10, after: 14.5, mdc: 3, verdict: verdict) },
                                                  cautions: ComparabilityIssue.allCases))
            for metric in metrics {
                comparisons.append(Fixture.comparison([Fixture.change(metric, before: 20, after: 12, mdc: 2.5, verdict: verdict)]))
            }
        }
        var distinct = Set<String>()
        for comparison in comparisons {
            distinct.formUnion(composer.comparisonSummary(for: comparison, focusMetrics: [.footLandingDistance]).allStrings)
        }
        XCTAssertEqual(Set(comparisons.map { composer.comparisonSummary(for: $0).overall }), [.realChange, .withinNoise, .notComparable, nil])
        assertClean(Array(distinct), "comparison summaries")
        XCTAssertTrue(distinct.allSatisfy { !Lint.looksLikeScore($0) })
    }

    // MARK: - The lint itself

    func testTheLintCatchesWhatItIsThereToCatch() {
        let bad = [
            "This drill will prevent injury.", "It lowers your injury risk.", "We do not diagnose anything.",
            "A treatment for sore knees.", "Overstriding causes knee trouble.", "Lab-quality numbers.",
            "This is not medical advice.", "A healthy stride.", "It cures a heavy landing.",
            "Stay clear of injuries with this drill.", "Your form score is 82/100.", "Rated 7 out of 10.",
            "Switch to a forefoot strike.", "The correct foot strike is under your hips.",
            "This is guaranteed to work.",
            // Spelled in two parts so a repo-wide scan for these words finds only real uses.
            "It reduces over" + "pro" + "nation.", "Your rear" + "foot angle is large.", "Mild supi" + "nation on the left.",
        ]
        for text in bad {
            XCTAssertFalse(CoachingCopyLint.isClean(text), text)
        }
        let good = [
            "A cadence 5 to 10 % higher at the same speed is associated with lower load at the knee and hip in lab studies.",
            "Your cadence is lower than is typical for runners at your pace.",
            "Run on the treadmill because it is easier to film.", "Keep your current rhythm and stay accurate.",
        ]
        for text in good {
            XCTAssertEqual(CoachingCopyLint.violations(in: text), [], text)
        }
        XCTAssertTrue(CoachingCopyLint.mentionsFixedCadence("Aim for 180 steps per minute."))
        XCTAssertFalse(CoachingCopyLint.mentionsFixedCadence("Aim for 168–176 steps per minute."))
        XCTAssertFalse(CoachingCopyLint.mentionsFixedCadence("Hold for 1800 metres."))
    }
}
