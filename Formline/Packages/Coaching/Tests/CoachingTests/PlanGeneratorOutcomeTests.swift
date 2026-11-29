import Core
import XCTest
@testable import Coaching

/// Re-film date, the non-Focus plans, flags and robustness. Shape and progression are in `PlanGeneratorTests`.
final class PlanGeneratorOutcomeTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }

    private func generator(flags: FeatureFlags = .defaults) -> PlanGenerator {
        PlanGenerator(flags: flags, calendar: utc)
    }

    private func plan(_ targets: [FocusTarget], level: DrillLevel = .beginner, flags: FeatureFlags = .defaults,
                      library: DrillLibrary? = nil) throws -> CoachingPlan {
        try generator(flags: flags).plan(
            for: FocusSelection(state: .priorities, items: targets.map { Fixture.focusItem($0) }),
            library: library ?? Fixture.library(), level: level, date: Fixture.date)
    }

    private let overstride = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)
    private let bounce = FocusTarget(metric: .verticalOscillation, direction: .aboveBand)

    // MARK: - Re-film

    /// "A re-film date exactly 21 days after the plan date."
    func testRefilmDateIsExactlyTwentyOneDaysAfterThePlanDate() throws {
        let plan = try plan([overstride])
        let refilm = try XCTUnwrap(plan.refilm)
        XCTAssertEqual(plan.startDate, Fixture.date)
        XCTAssertEqual(refilm.date.timeIntervalSince(Fixture.date), 21 * 86_400, accuracy: 0)
        XCTAssertEqual(utc.dateComponents([.day], from: Fixture.date, to: refilm.date).day, 21)
        XCTAssertEqual(CoachingPlan.refilmAfterDays, 21)
    }

    /// 21 calendar days, at the same time of day, even when the clocks change in between.
    func testRefilmDateKeepsTheTimeOfDayAcrossAClockChange() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        // 1 March 2026, 09:00 in New York; clocks go forward on 8 March.
        let start = try XCTUnwrap(newYork.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 9)))
        let refilm = PlanGenerator(calendar: newYork).refilmDate(after: start)
        let parts = newYork.dateComponents([.year, .month, .day, .hour, .minute], from: refilm)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour, parts.minute], [2026, 3, 22, 9, 0])
        XCTAssertEqual(refilm.timeIntervalSince(start), 21 * 86_400 - 3_600, accuracy: 0)
    }

    /// "A reminder to film the same way (same side, surface, speed)."
    func testRefilmReminderSaysToFilmTheSameWay() throws {
        let refilm = try XCTUnwrap(plan([overstride]).refilm)
        for word in ["same side", "same surface", "same speed"] {
            XCTAssertTrue(refilm.message.contains(word), refilm.message)
        }
        XCTAssertEqual(refilm.checklist.count, 3)
        XCTAssertTrue(refilm.checklist[0].contains("Same side"))
        XCTAssertTrue(refilm.checklist[1].contains("Same surface"))
        XCTAssertTrue(refilm.checklist[2].contains("Same speed"))
    }

    func testRefilmReminderNamesHowTheClipWasFilmed() throws {
        let analysis = Fixture.analysis(focusedOn: [overstride])
        let plan = try generator().plan(for: analysis, library: Fixture.library(), level: .beginner, date: Fixture.date)
        let checklist = try XCTUnwrap(plan.refilm).checklist
        XCTAssertEqual(checklist[0], "Same side: your left side facing the camera")
        XCTAssertEqual(checklist[1], "Same surface: the treadmill")
        XCTAssertEqual(RefilmConditions(analysis), RefilmConditions(view: .side, environment: .treadmill, nearSide: .left))

        let rear = PlanCopy.refilmChecklist(RefilmConditions(view: .rear, environment: .outdoor))
        XCTAssertEqual(rear[0], "Same view: from directly behind")
        XCTAssertTrue(rear[1].contains("outdoors"))
    }

    // MARK: - Other Focus states

    /// "`.nothingStandsOut` → a light maintenance plan."
    func testNothingStandsOutGivesALightMaintenancePlan() throws {
        let library = try Fixture.library()
        for level in DrillLevel.allCases {
            let plan = generator().plan(for: FocusSelection(state: .nothingStandsOut), library: library, level: level, date: Fixture.date)
            XCTAssertEqual(plan.kind, .maintenance)
            XCTAssertTrue(plan.focus.isEmpty)
            XCTAssertEqual(plan.weeks.count, 3)
            for week in plan.weeks {
                XCTAssertEqual(week.sessions.count, 2, "light: two sessions a week")
                for session in week.sessions {
                    XCTAssertTrue((1...2).contains(session.drills.count))
                    XCTAssertLessThanOrEqual(session.totalMinutes, 10)
                    XCTAssertNil(session.runCue, "nothing to change, so no cue to carry into running")
                    for drill in session.drills {
                        let source = try XCTUnwrap(library.drill(id: drill.drillID))
                        XCTAssertNotEqual(source.category, .cuedRunning)
                        XCTAssertLessThanOrEqual(source.level, level)
                    }
                }
            }
            XCTAssertEqual(try XCTUnwrap(plan.refilm).date.timeIntervalSince(Fixture.date), 21 * 86_400, accuracy: 0)
            // Variety from week to week.
            XCTAssertNotEqual(plan.weeks[0].sessions.map { $0.drills.map(\.drillID) }, plan.weeks[1].sessions.map { $0.drills.map(\.drillID) })
        }
    }

    /// "`.notEnoughConfidence` → no drills, only "film again" guidance."
    func testNotEnoughConfidenceGivesNoDrillsOnlyFilmAgainGuidance() throws {
        let plan = try generator().plan(for: FocusSelection(state: .notEnoughConfidence), library: Fixture.library(), level: .beginner,
                                        date: Fixture.date, confidenceReasons: [.poorPerpendicularity, .runnerTooSmall])
        XCTAssertEqual(plan.kind, .filmAgain)
        XCTAssertTrue(plan.weeks.isEmpty)
        XCTAssertTrue(plan.sessions.isEmpty)
        XCTAssertTrue(plan.focus.isEmpty)
        XCTAssertNil(plan.refilm, "the advice is to film again now, not in three weeks")
        XCTAssertTrue(plan.headline.contains("Film again"))
        XCTAssertEqual(plan.guidance.count, 4)
        XCTAssertEqual(plan.guidance[0], FilmingGuidance.tip(for: .poorPerpendicularity))
        XCTAssertEqual(plan.guidance[1], FilmingGuidance.tip(for: .runnerTooSmall))

        let generic = try generator().plan(for: FocusSelection(state: .notEnoughConfidence), library: Fixture.library(), level: .advanced, date: Fixture.date)
        XCTAssertEqual(generic.guidance, FilmingGuidance.basics)
    }

    func testAnalysisConveniencePassesReasonsToTheFilmAgainGuidance() throws {
        let analysis = Fixture.notEnoughConfidence(reasons: [.unsteadyCamera])
        let plan = try generator().plan(for: analysis, library: Fixture.library(), level: .beginner, date: Fixture.date)
        XCTAssertEqual(plan.kind, .filmAgain)
        XCTAssertEqual(plan.guidance.first, FilmingGuidance.tip(for: .unsteadyCamera))
    }

    /// A Focus the app cannot speak to (flag off, or a metric that is never a Focus) is not guessed at.
    func testAFocusWithoutACueFallsBackToFilmAgain() throws {
        let gated = try plan([FocusTarget(metric: .pelvicDropLeft, direction: .aboveBand)], flags: .defaults)
        XCTAssertEqual(gated.kind, .filmAgain)
        let footStrike = try plan([FocusTarget(metric: .footStrikeAngle, direction: .aboveBand)])
        XCTAssertEqual(footStrike.kind, .filmAgain)
        let empty = try generator().plan(for: FocusSelection(state: .priorities, items: []), library: Fixture.library(), level: .beginner, date: Fixture.date)
        XCTAssertEqual(empty.kind, .filmAgain)
    }

    // MARK: - Flags, robustness, determinism

    func testPlansUseOnlyMVPDrillsUnlessTheExtendedLibraryIsOn() throws {
        let library = try Fixture.library()
        let hipDrop = FocusTarget(metric: .pelvicDropLeft, direction: .aboveBand)
        let off = try plan([hipDrop], flags: Fixture.metricFlagsOnLibraryOff, library: library)
        XCTAssertEqual(off.kind, .focus)
        XCTAssertFalse(off.sessions.flatMap(\.drills).isEmpty)
        for drill in off.sessions.flatMap(\.drills) {
            XCTAssertEqual(library.drill(id: drill.drillID)?.release, .mvp)
        }
        let on = try plan([hipDrop], flags: Fixture.allFlagsOn, library: library)
        XCTAssertTrue(on.sessions.flatMap(\.drills).contains { library.drill(id: $0.drillID)?.release == .v1_1 })
    }

    func testAnEmptyLibraryStillGivesACueOnlyPlan() throws {
        let plan = try plan([overstride], library: DrillLibrary(version: 1, drills: []))
        XCTAssertEqual(plan.kind, .focus)
        XCTAssertEqual(plan.weeks.count, 3)
        XCTAssertTrue(plan.sessions.allSatisfy { $0.drills.isEmpty && $0.runCue != nil })
    }

    func testADrillLongerThanTheCapIsNeverOffered() throws {
        let long = Drill(id: "long-drill", title: "Long Drill", summary: "A long one.", category: .strength, level: .beginner, minutes: 15,
                         dosage: "1 × 15 min", steps: ["One.", "Two.", "Three."], cue: "Steady.", treadmillFriendly: true,
                         targets: [overstride], media: "long-drill.mp4")
        let short = Drill(id: "short-drill", title: "Short Drill", summary: "A short one.", category: .technique, level: .beginner, minutes: 7,
                          dosage: "1 × 7 min", steps: ["One.", "Two.", "Three."], cue: "Light.", treadmillFriendly: true,
                          targets: [overstride], media: "short-drill.mp4")
        let other = Drill(id: "other-drill", title: "Other Drill", summary: "Another one.", category: .technique, level: .beginner, minutes: 7,
                          dosage: "1 × 7 min", steps: ["One.", "Two.", "Three."], cue: "Tall.", treadmillFriendly: true,
                          targets: [overstride], media: "other-drill.mp4")
        let plan = try plan([overstride], library: DrillLibrary(version: 1, drills: [long, short, other]))
        for session in plan.sessions {
            XCTAssertFalse(session.drills.contains { $0.drillID == "long-drill" })
            XCTAssertLessThanOrEqual(session.totalMinutes, 12)
            XCTAssertEqual(session.drills.map(\.drillID), ["short-drill"], "two 7-minute drills would break the 12-minute cap")
        }
    }

    func testHarderDrillsAreUsedOnlyWhenNothingElseTargetsTheFocus() throws {
        let hard = Drill(id: "hard-drill", title: "Hard Drill", summary: "A hard one.", category: .plyometric, level: .advanced, minutes: 4,
                         dosage: "3 × 10", steps: ["One.", "Two.", "Three."], cue: "Spring.", treadmillFriendly: true,
                         targets: [overstride], media: "hard-drill.mp4")
        let plan = try plan([overstride], level: .beginner, library: DrillLibrary(version: 1, drills: [hard]))
        XCTAssertEqual(plan.sessions.first?.drills.map(\.drillID), ["hard-drill"])
    }

    func testPlansAreDeterministicAndCodable() throws {
        let first = try plan([overstride, bounce], level: .intermediate)
        let second = try plan([overstride, bounce], level: .intermediate)
        XCTAssertEqual(first, second)
        let decoded = try JSONDecoder().decode(CoachingPlan.self, from: JSONEncoder().encode(first))
        XCTAssertEqual(decoded, first)
    }

    func testLowCadencePlanCarriesThePersonalRange() throws {
        let analysis = Fixture.analysis(focusedOn: [FocusTarget(metric: .cadence, direction: .belowBand)])
        let cadence = try XCTUnwrap(analysis.value(for: .cadence)?.value)
        let plan = try generator().plan(for: analysis, library: Fixture.library(), level: .beginner, date: Fixture.date)
        let range = try XCTUnwrap(CadenceRange(currentCadence: cadence))
        XCTAssertTrue(plan.focus[0].cue.whatToTry.contains(range.text))
    }
}
