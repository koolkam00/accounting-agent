import Core
import XCTest
@testable import Coaching

/// The plan rules checked over EVERY ordered pair of MVP Focus targets and every level (the first suite samples
/// twenty pairs), with the expected numbers written out here instead of read from `PlanGenerator`'s constants,
/// and with session minutes added up from the library, not from the plan's own copies.
final class PlanInvariantIndependentTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }

    private func plan(_ targets: [FocusTarget], level: DrillLevel, flags: FeatureFlags = .defaults, library: DrillLibrary) -> CoachingPlan {
        PlanGenerator(flags: flags, calendar: utc).plan(
            for: FocusSelection(state: .priorities, items: targets.map { Fixture.focusItem($0) }),
            library: library, level: level, date: Fixture.date)
    }

    /// Every ordered pair of MVP side targets on different metrics: 20 × 18 = 360.
    private var everyPair: [[FocusTarget]] {
        let targets = FocusCatalog.mvpSideTargets
        return targets.flatMap { first in targets.filter { $0.metric != first.metric }.map { [first, $0] } }
    }

    private func minuteCap(_ level: DrillLevel) -> Int {
        switch level {
        case .beginner: 12   // "≤ 12 minutes each for beginners"
        case .intermediate: 15
        case .advanced: 20
        }
    }

    private func drillIDs(_ week: PlanWeek) -> [String] { week.sessions.first?.drills.map(\.drillID) ?? [] }

    // MARK: - Hard rules, exhaustively

    /// "At most 2 focus items", "3 weeks, 2–3 short sessions per week", "≤ 12 minutes each for beginners",
    /// "a re-film date exactly 21 days after the plan date".
    func testEveryTwoFocusPlanAtEveryLevelKeepsTheHardRules() throws {
        let library = try Fixture.library()
        XCTAssertEqual(everyPair.count, 360)
        for level in DrillLevel.allCases {
            for targets in everyPair {
                let plan = plan(targets, level: level, library: library)
                let label = "\(targets.map { "\($0.metric.rawValue) \($0.direction.rawValue)" }) \(level.rawValue)"
                XCTAssertEqual(plan.kind, .focus, label)
                XCTAssertEqual(plan.focus.map { FocusTarget($0.item) }, targets, label)
                XCTAssertEqual(plan.weeks.count, 3, label)
                XCTAssertEqual(plan.refilm?.date, Fixture.date.addingTimeInterval(21 * 24 * 60 * 60), label)

                for week in plan.weeks {
                    XCTAssertTrue(week.sessions.count == 2 || week.sessions.count == 3, label)
                    for session in week.sessions {
                        let sources = try session.drills.map { try XCTUnwrap(library.drill(id: $0.drillID), $0.drillID) }
                        XCTAssertLessThanOrEqual(sources.reduce(0) { $0 + $1.minutes }, minuteCap(level), "\(label) \(session.id)")
                        XCTAssertFalse(sources.isEmpty, label)
                        XCTAssertEqual(Set(sources.map(\.id)).count, sources.count, "\(label): a drill twice in one session")
                        for source in sources {
                            XCTAssertTrue(targets.contains { source.targets.contains($0) }, "\(label): \(source.id) is for neither Focus")
                            XCTAssertEqual(source.release, .mvp, "\(label): default flags never reach a v1.1 drill")
                            XCTAssertLessThanOrEqual(source.level, level, "\(label): \(source.id) is too hard for this level")
                        }
                    }
                }
                // Both things get work in the very first session.
                let first = try (plan.weeks.first?.sessions.first?.drills ?? []).map { try XCTUnwrap(library.drill(id: $0.drillID)) }
                for target in targets {
                    XCTAssertTrue(first.contains { $0.targets.contains(target) }, "\(label): week 1 skips \(target.metric.rawValue)")
                }
            }
        }
    }

    /// A drill never leaves the plan and comes back, and the plan never shrinks to nothing: weeks 1–2 only add,
    /// week 3 may drop the first drill.
    func testDrillsOnlyEverJoinOrRetireOnce() throws {
        let library = try Fixture.library()
        for level in DrillLevel.allCases {
            for targets in FocusCatalog.mvpSideTargets.map({ [$0] }) + everyPair {
                let weeks = plan(targets, level: level, library: library).weeks.map(drillIDs)
                XCTAssertEqual(Array(weeks[1].prefix(weeks[0].count)), weeks[0], "week 2 starts with week 1's drills")
                let retired = Set(weeks[1]).subtracting(weeks[2])
                XCTAssertLessThanOrEqual(retired.count, 1, "at most one drill retires in week 3")
                XCTAssertTrue(Set(weeks[0]).subtracting(weeks[1]).isEmpty)
            }
        }
    }

    /// "Harder drills are used only when nothing at or below the runner's level targets the pair." Drills
    /// that already serve the other Focus still target the pair, so a beginner is not handed an advanced drill
    /// just because the easy ones are taken.
    func testSharedEasyDrillsDoNotPushABeginnerOntoAHardDrill() throws {
        let overstride = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
        let bounce = FocusTarget(metric: .verticalOscillation, direction: .aboveBand)
        func drill(_ id: String, _ level: DrillLevel, _ targets: [FocusTarget]) -> Drill {
            Drill(id: id, title: id, summary: "A test drill.", category: .technique, level: level, minutes: 3, dosage: "3 × 20 m",
                  steps: ["One.", "Two.", "Three."], cue: "Light.", treadmillFriendly: false, targets: targets, media: id + ".mp4")
        }
        let library = try DrillLibrary(version: 1, drills: [
            drill("shared-one", .beginner, [overstride, bounce]),
            drill("shared-two", .beginner, [overstride, bounce]),
            drill("hard-bounce", .advanced, [bounce]),
        ])
        let beginner = plan([overstride, bounce], level: .beginner, library: library)
        XCTAssertEqual(Set(beginner.sessions.flatMap(\.drills).map(\.drillID)), ["shared-one", "shared-two"])
        // An advanced runner is offered it, and so is a beginner when it is the only drill there is.
        XCTAssertTrue(plan([overstride, bounce], level: .advanced, library: library).sessions.flatMap(\.drills).contains { $0.drillID == "hard-bounce" })
        let onlyHard = try DrillLibrary(version: 1, drills: [drill("hard-bounce", .advanced, [bounce])])
        XCTAssertEqual(plan([bounce], level: .beginner, library: onlyHard).sessions.first?.drills.map(\.drillID), ["hard-bounce"])
    }

    // MARK: - Week notes tell the truth

    /// The week notes describe the sessions as they are: "plus one more" only when week 2 really adds a drill,
    /// "A new drill joins" only when week 3 really has a drill that week 2 did not.
    func testWeekNotesNeverAnnounceADrillThatIsNotThere() throws {
        let library = try Fixture.library()
        var announced = 0, repeated = 0
        for flags in [FeatureFlags.defaults, Fixture.metricFlagsOnLibraryOff, Fixture.allFlagsOn] {
            for level in DrillLevel.allCases {
                let singles = FocusCatalog.eligibleTargets(flags: flags).map { [$0] }
                for targets in singles + (flags == .defaults ? everyPair : []) {
                    let plan = plan(targets, level: level, flags: flags, library: library)
                    let weeks = plan.weeks.map(drillIDs)
                    let label = "\(targets.map { "\($0.metric.rawValue) \($0.direction.rawValue)" }) \(level.rawValue)"

                    let weekTwoAdds = !Set(weeks[1]).subtracting(weeks[0]).isEmpty
                    XCTAssertEqual(plan.weeks[1].note.contains("plus one more"), weekTwoAdds, "\(label): \(plan.weeks[1].note)")
                    let weekThreeAdds = !Set(weeks[2]).subtracting(weeks[1]).isEmpty
                    XCTAssertEqual(plan.weeks[2].note.contains("new drill"), weekThreeAdds, "\(label): \(plan.weeks[2].note)")
                    announced += weekThreeAdds ? 1 : 0
                    repeated += weekThreeAdds ? 0 : 1
                }
            }
        }
        XCTAssertGreaterThan(announced, 100, "both kinds of week 3 occur with the bundled library")
        XCTAssertGreaterThan(repeated, 10)
    }

    /// Shin angle below band has exactly three beginner drills, so week 3 repeats week 2: the note must not
    /// promise a new one.
    func testAShortDrillListRepeatsHonestly() throws {
        let library = try Fixture.library()
        let plan = plan([FocusTarget(metric: .shankAngleAtIC, direction: .belowBand)], level: .beginner, library: library)
        XCTAssertEqual(drillIDs(plan.weeks[2]), drillIDs(plan.weeks[1]))
        XCTAssertEqual(plan.weeks[2].note, "The same drills, and the cue moves into your easy runs for longer stretches.")
        XCTAssertEqual(plan.weeks[1].note, "The same drills plus one more. Stop each drill while it still feels crisp.")
    }

    func testACueOnlyPlanDoesNotTalkAboutDrillsInItsWeekNotes() throws {
        let empty = try DrillLibrary(version: 1, drills: [])
        let plan = plan([FocusTarget(metric: .cadence, direction: .belowBand)], level: .beginner, library: empty)
        XCTAssertEqual(plan.weeks.count, 3)
        for week in plan.weeks {
            XCTAssertTrue(week.sessions.allSatisfy(\.drills.isEmpty))
            XCTAssertFalse(week.note.lowercased().contains("drill"), week.note)
            XCTAssertTrue(week.note.contains("cue"), week.note)
        }
        XCTAssertEqual(Set(plan.weeks.map(\.note)).count, 3)
    }

    // MARK: - Re-film reminder

    /// "A reminder to film the same way (same side, surface, speed)." An out-and-back clip shows both sides, so
    /// the reminder must not name one of them.
    func testRefilmReminderDoesNotNameASideForAnOutAndBackClip() throws {
        let library = try Fixture.library()
        let overstride = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
        var analysis = Fixture.analysis(focusedOn: [overstride])
        analysis.capture.environment = .outdoor
        analysis.gait.passes = [
            RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: 90, direction: .leftToRight, nearSide: .left),
            RunPass(index: 1, firstFrameIndex: 200, lastFrameIndex: 290, direction: .rightToLeft, nearSide: .right),
        ]
        let both = RefilmConditions(analysis)
        XCTAssertTrue(both.filmedBothDirections)
        XCTAssertNil(both.nearSide)
        let checklist = try XCTUnwrap(PlanGenerator(calendar: utc).plan(for: analysis, library: library, level: .beginner, date: Fixture.date).refilm).checklist
        XCTAssertEqual(checklist[0], "Same sides: run past the camera in both directions again")
        XCTAssertFalse(checklist[0].contains("left") || checklist[0].contains("right"))
        XCTAssertTrue(checklist[1].contains("outdoors"))

        // One pass: the side GaitKit found wins over the capture fingerprint (which says left).
        analysis.gait.passes = [RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: 90, direction: .rightToLeft, nearSide: .right)]
        XCTAssertEqual(RefilmConditions(analysis), RefilmConditions(view: .side, environment: .outdoor, nearSide: .right))
        XCTAssertEqual(PlanCopy.refilmChecklist(RefilmConditions(analysis))[0], "Same side: your right side facing the camera")

        // No pass names a side: fall back to the fingerprint.
        analysis.gait.passes = []
        XCTAssertEqual(RefilmConditions(analysis).nearSide, .left)
        XCTAssertFalse(RefilmConditions(analysis).filmedBothDirections)
    }

    func testARearViewReminderNeverNamesASide() {
        var analysis = Fixture.analysis(focusedOn: [FocusTarget(metric: .pelvicDropLeft, direction: .aboveBand)])
        analysis.capture.fingerprint.nearSide = .left
        let conditions = RefilmConditions(analysis)
        XCTAssertEqual(conditions.view, .rear)
        XCTAssertNil(conditions.nearSide)
        XCTAssertEqual(PlanCopy.refilmChecklist(conditions)[0], "Same view: from directly behind")
    }

    // MARK: - Copy over every plan

    /// Contract A.11 with Core's `CopySafety` alone, over every string of every two-Focus beginner plan, the
    /// maintenance plan and the film-again plan; and no plan names 180.
    func testEveryPlanStringPassesCopySafety() throws {
        let library = try Fixture.library()
        var strings = Set<String>()
        for targets in everyPair { strings.formUnion(plan(targets, level: .beginner, library: library).allStrings) }
        let generator = PlanGenerator(calendar: utc)
        for state in [FocusState.nothingStandsOut, .notEnoughConfidence] {
            strings.formUnion(generator.plan(for: FocusSelection(state: state), library: library, level: .beginner, date: Fixture.date,
                                             confidenceReasons: ConfidenceReason.allCases).allStrings)
        }
        XCTAssertGreaterThan(strings.count, 150)
        for string in strings {
            XCTAssertEqual(CopySafety.violations(in: string), [], string)
            XCTAssertNil(string.range(of: #"\b180\b"#, options: .regularExpression), string)
        }
    }
}
