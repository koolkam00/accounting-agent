import Core
import XCTest
@testable import Coaching

final class PlanGeneratorTests: XCTestCase {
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

    // MARK: - Shape

    /// "At most 2 focus items."
    func testAPlanNeverHasMoreThanTwoFocusItems() throws {
        let three = [overstride, bounce, FocusTarget(metric: .cadence, direction: .belowBand)]
        let plan = try plan(three)
        XCTAssertEqual(plan.focus.map(\.item.metric), [.footLandingDistance, .verticalOscillation])
        XCTAssertEqual(try self.plan([overstride]).focus.count, 1)
    }

    /// "3 weeks, 2–3 short sessions per week."
    func testEveryFocusPlanIsThreeWeeksOfTwoOrThreeSessions() throws {
        let library = try Fixture.library()
        for level in DrillLevel.allCases {
            for target in FocusCatalog.eligibleTargets(flags: Fixture.allFlagsOn) {
                let plan = try plan([target], level: level, flags: Fixture.allFlagsOn, library: library)
                XCTAssertEqual(plan.kind, .focus)
                XCTAssertEqual(plan.weeks.map(\.number), [1, 2, 3])
                for week in plan.weeks {
                    XCTAssertTrue((2...3).contains(week.sessions.count), "\(target.metric.rawValue) week \(week.number)")
                    XCTAssertEqual(week.sessions.map(\.number), Array(1...week.sessions.count))
                    for session in week.sessions {
                        XCTAssertFalse(session.drills.isEmpty, "\(target.metric.rawValue) \(target.direction.rawValue) \(level)")
                        XCTAssertEqual(Set(session.drills.map(\.drillID)).count, session.drills.count, "no drill twice in a session")
                        XCTAssertNotNil(session.runCue)
                    }
                }
                XCTAssertEqual(Set(plan.sessions.map(\.id)).count, plan.sessions.count)
            }
        }
    }

    /// "≤ 12 minutes each for beginners."
    func testBeginnerSessionsNeverExceedTwelveMinutes() throws {
        let library = try Fixture.library()
        XCTAssertEqual(PlanGenerator.sessionMinuteCap(for: .beginner), 12)
        let single = FocusCatalog.eligibleTargets(flags: Fixture.allFlagsOn).map { [$0] }
        for targets in single + Fixture.targetPairs {
            let plan = try plan(targets, level: .beginner, flags: Fixture.allFlagsOn, library: library)
            for session in plan.sessions {
                XCTAssertLessThanOrEqual(session.totalMinutes, 12, "\(targets.map(\.metric.rawValue)) \(session.id)")
                XCTAssertGreaterThan(session.totalMinutes, 0)
                XCTAssertTrue(session.drills.allSatisfy { $0.level == .beginner }, "beginners get beginner drills when they exist")
            }
        }
    }

    func testSessionsRespectTheCapForEveryLevel() throws {
        let library = try Fixture.library()
        for level in DrillLevel.allCases {
            let cap = PlanGenerator.sessionMinuteCap(for: level)
            for targets in FocusCatalog.mvpSideTargets.map({ [$0] }) + Fixture.targetPairs {
                for session in try plan(targets, level: level, library: library).sessions {
                    XCTAssertLessThanOrEqual(session.totalMinutes, cap, "\(level) \(session.id)")
                    XCTAssertTrue(session.drills.allSatisfy { $0.level <= level })
                }
            }
        }
        XCTAssertLessThanOrEqual(PlanGenerator.sessionMinuteCap(for: .advanced), 20, "sessions stay short for everyone")
    }

    func testEveryPlanDrillTargetsOneOfTheFocusItemsAndComesFromTheLibrary() throws {
        let library = try Fixture.library()
        for targets in FocusCatalog.mvpSideTargets.map({ [$0] }) + Fixture.targetPairs {
            let plan = try plan(targets, level: .intermediate, library: library)
            for drill in plan.sessions.flatMap(\.drills) {
                let source = try XCTUnwrap(library.drill(id: drill.drillID))
                XCTAssertTrue(targets.contains { source.targets($0) }, "\(drill.drillID) does not target the focus")
                XCTAssertEqual(drill.title, source.title)
                XCTAssertEqual(drill.dosage, source.dosage)
                XCTAssertEqual(drill.minutes, source.minutes)
            }
        }
    }

    func testATwoFocusPlanWorksOnBothInTheFirstWeek() throws {
        let library = try Fixture.library()
        for targets in Fixture.targetPairs {
            let plan = try plan(targets, level: .beginner, library: library)
            let firstWeek = try plan.weeks[0].sessions[0].drills.map { try XCTUnwrap(library.drill(id: $0.drillID)) }
            for target in targets {
                XCTAssertTrue(firstWeek.contains { $0.targets(target) }, "week 1 has nothing for \(target.metric.rawValue)")
            }
            // One cue at a time: sessions alternate between the two cues.
            let cues = plan.weeks[0].sessions.compactMap(\.runCue?.cueHeadline)
            XCTAssertEqual(cues, [plan.focus[0].cue.headline, plan.focus[1].cue.headline])
        }
    }

    // MARK: - Progression

    /// "Drills progress week to week": week 2 keeps week 1's drills and adds one, week 3 brings in a new
    /// drill, the cue is held for longer in ordinary running each week, and sessions never get fewer.
    func testDrillsProgressWeekToWeek() throws {
        let library = try Fixture.library()
        for level in DrillLevel.allCases {
            for target in FocusCatalog.mvpSideTargets {
                let plan = try plan([target], level: level, library: library)
                let weekly = plan.weeks.map { Set($0.sessions[0].drills.map(\.drillID)) }
                let label = "\(target.metric.rawValue) \(target.direction.rawValue) \(level)"

                XCTAssertTrue(weekly[1].isSuperset(of: weekly[0]), "\(label): week 2 builds on week 1")
                XCTAssertGreaterThanOrEqual(plan.weeks[1].sessions[0].totalMinutes, plan.weeks[0].sessions[0].totalMinutes, label)
                XCTAssertFalse(weekly[2].subtracting(weekly[0]).isEmpty, "\(label): week 3 has a drill week 1 did not")

                let cueSeconds = plan.weeks.map { $0.sessions[0].runCue?.totalSeconds ?? 0 }
                XCTAssertEqual(cueSeconds, [120, 180, 360], label)
                let sessionCounts = plan.weeks.map(\.sessions.count)
                XCTAssertEqual(sessionCounts, sessionCounts.sorted(), label)

                // Within a week every session is the same routine: drills are learned by repetition.
                for week in plan.weeks {
                    XCTAssertEqual(Set(week.sessions.map { $0.drills.map(\.drillID) }).count, 1, label)
                }
                // The hardest drill of a week is never easier than the week before.
                let hardest = plan.weeks.map { $0.sessions[0].drills.map(\.level).max() ?? .beginner }
                XCTAssertEqual(hardest, hardest.sorted(), label)
            }
        }
    }

    /// With the bundled library a beginner always gets a new drill in week 2 and another in week 3.
    func testABeginnerMeetsANewDrillEveryWeek() throws {
        let library = try Fixture.library()
        for target in FocusCatalog.mvpSideTargets {
            let plan = try plan([target], level: .beginner, library: library)
            let weekly = plan.weeks.map { Set($0.sessions[0].drills.map(\.drillID)) }
            let label = "\(target.metric.rawValue) \(target.direction.rawValue)"
            XCTAssertEqual(weekly[0].count, 2, label)
            XCTAssertEqual(weekly[1].count, 3, label)
            XCTAssertEqual(weekly[1].subtracting(weekly[0]).count, 1, label)
            XCTAssertGreaterThanOrEqual(weekly[2].count, 2, label)
            XCTAssertEqual(plan.weeks.map(\.sessions.count), [2, 2, 3], label)
            XCTAssertGreaterThan(plan.weeks[2].totalMinutes, plan.weeks[0].totalMinutes, label)
        }
    }

    /// With two Focus items the plan still gets harder, not easier, with the bundled library.
    func testATwoFocusPlanNeverGetsEasier() throws {
        let library = try Fixture.library()
        for level in DrillLevel.allCases {
            for targets in Fixture.targetPairs {
                let plan = try plan(targets, level: level, library: library)
                let weekly = plan.weeks.map { Set($0.sessions[0].drills.map(\.drillID)) }
                let label = "\(targets.map { $0.metric.rawValue + " " + $0.direction.rawValue }) \(level)"
                XCTAssertTrue(weekly[1].isSuperset(of: weekly[0]), "\(label): week 2 builds on week 1")
                XCTAssertFalse(weekly[2].subtracting(weekly[0]).isEmpty, "\(label): week 3 has a drill week 1 did not")
                let hardest = plan.weeks.map { $0.sessions[0].drills.map(\.level).max() ?? .beginner }
                XCTAssertGreaterThanOrEqual(hardest[2], hardest[0], label)
                XCTAssertEqual(plan.weeks.map { $0.sessions[0].runCue?.totalSeconds ?? 0 }, [120, 180, 360], label)
            }
        }
    }

    func testHigherLevelsAreOfferedHarderDrills() throws {
        let advanced = try plan([overstride], level: .advanced)
        let beginner = try plan([overstride], level: .beginner)
        XCTAssertTrue(advanced.sessions.flatMap(\.drills).contains { $0.level > .beginner })
        XCTAssertTrue(beginner.sessions.flatMap(\.drills).allSatisfy { $0.level == .beginner })
        XCTAssertEqual(advanced.weeks.map(\.sessions.count), [3, 3, 3])
        XCTAssertEqual(try plan([overstride], level: .intermediate).weeks.map(\.sessions.count), [2, 3, 3])
    }
}
