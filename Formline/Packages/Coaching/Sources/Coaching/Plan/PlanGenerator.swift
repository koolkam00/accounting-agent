import Core
import Foundation

/// Builds a three-week plan from the Focus. Pure and deterministic: the same inputs give the same plan.
public struct PlanGenerator: Sendable {
    /// Decide which drills exist and which metrics can be coached.
    public let flags: FeatureFlags
    /// Used only to add 21 calendar days for the re-film date.
    public let calendar: Calendar

    /// - Parameters:
    ///   - flags: Decide which drills exist (`extendedDrillLibrary`) and which metrics can be coached.
    ///   - calendar: Defaults to the Gregorian calendar in the device's time zone; tests pass a fixed one.
    public init(flags: FeatureFlags = .defaults, calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.flags = flags
        self.calendar = calendar
    }

    /// Longest session for a level. Beginners never get more than 12 minutes.
    public static func sessionMinuteCap(for level: DrillLevel) -> Int {
        switch level {
        case .beginner: 12
        case .intermediate: 15
        case .advanced: 20
        }
    }

    /// Sessions in weeks 1, 2 and 3. Always two or three.
    public static func sessionsPerWeek(for level: DrillLevel) -> [Int] {
        switch level {
        case .beginner: [2, 2, 3]
        case .intermediate: [2, 3, 3]
        case .advanced: [3, 3, 3]
        }
    }

    /// Repetitions × seconds of holding the cue during an easy run, for weeks 1, 2 and 3.
    public static let runCueProgression: [(repetitions: Int, secondsEach: Int)] = [(4, 30), (6, 30), (6, 60)]
    /// A maintenance plan is two sessions a week of at most this many minutes.
    public static let maintenanceSessionsPerWeek = 2
    /// A maintenance session is never longer than this many minutes.
    public static let maintenanceSessionMinuteCap = 10

    /// - Parameters:
    ///   - focus: The session's Focus. At most two items are used.
    ///   - level: The runner's level; it sets the drills offered and the session length.
    ///   - date: The plan date. The re-film date is exactly 21 calendar days later.
    ///   - metrics: The session's values, for the personal cadence range and band wording in cues.
    ///   - conditions: How the clip was filmed, so the reminder can name what to repeat.
    ///   - confidenceReasons: Why confidence was reduced; tailors the film-again guidance.
    public func plan(for focus: FocusSelection, library: DrillLibrary, level: DrillLevel, date: Date,
                     metrics: [MetricValue] = [], conditions: RefilmConditions? = nil,
                     confidenceReasons: [ConfidenceReason] = []) -> CoachingPlan {
        switch focus.state {
        case .priorities:
            let cueEngine = CueEngine(flags: flags)
            let items: [PlanFocus] = focus.items.compactMap { item in
                cueEngine.cue(for: item, metrics: metrics).map { PlanFocus(item: item, cue: $0) }
            }
            // A Focus we cannot speak to honestly gets no drills: ask for another clip instead of guessing.
            guard !items.isEmpty else { return filmAgainPlan(level: level, date: date, reasons: confidenceReasons) }
            return focusPlan(Array(items.prefix(FocusSelection.maximumItems)), library: library, level: level, date: date, conditions: conditions)
        case .nothingStandsOut:
            return maintenancePlan(library: library, level: level, date: date, conditions: conditions)
        case .notEnoughConfidence:
            return filmAgainPlan(level: level, date: date, reasons: confidenceReasons)
        }
    }

    /// The plan for a finished analysis: cues use its values, the reminder names how it was filmed.
    public func plan(for analysis: SessionAnalysis, library: DrillLibrary, level: DrillLevel, date: Date) -> CoachingPlan {
        let reasons = analysis.metrics.flatMap(\.confidence.reasons)
        return plan(for: analysis.focus, library: library, level: level, date: date, metrics: analysis.metrics,
                    conditions: RefilmConditions(analysis), confidenceReasons: reasons)
    }

    /// Exactly 21 calendar days after `date`, at the same time of day.
    public func refilmDate(after date: Date) -> Date {
        calendar.date(byAdding: .day, value: CoachingPlan.refilmAfterDays, to: date)
            ?? date.addingTimeInterval(Double(CoachingPlan.refilmAfterDays) * 86_400)
    }

    // MARK: - Plans

    private func focusPlan(_ focus: [PlanFocus], library: DrillLibrary, level: DrillLevel, date: Date, conditions: RefilmConditions?) -> CoachingPlan {
        let ladderBuilder = DrillLadder(library: library, flags: flags, level: level, sessionMinuteCap: Self.sessionMinuteCap(for: level))
        let ladder = ladderBuilder.ladder(for: focus.map { FocusTarget($0.item) })
        let sessionCounts = Self.sessionsPerWeek(for: level)

        let weeklyDrills: [[PlanDrill]] = (1...CoachingPlan.weekCount).map { week in
            ladderBuilder.drills(inWeek: week, ladder: ladder).map(PlanDrill.init)
        }
        let weeks: [PlanWeek] = (1...CoachingPlan.weekCount).map { week in
            let drills = weeklyDrills[week - 1]
            let previous = Set(week > 1 ? weeklyDrills[week - 2].map(\.drillID) : [])
            let note = PlanCopy.focusWeekNote(week: week, drillCount: drills.count,
                                              addsDrill: week > 1 && drills.contains { !previous.contains($0.drillID) })
            let practice = Self.runCueProgression[week - 1]
            let sessions: [PlanSession] = (1...sessionCounts[week - 1]).map { number in
                // One cue at a time: sessions alternate between the Focus items.
                let headline = focus[(number - 1) % focus.count].cue.headline
                let runCue = RunCuePractice(
                    repetitions: practice.repetitions, secondsEach: practice.secondsEach, cueHeadline: headline,
                    text: PlanCopy.runCue(repetitions: practice.repetitions, secondsEach: practice.secondsEach, headline: headline))
                return PlanSession(week: week, number: number, title: PlanCopy.sessionTitle(number), drills: drills, runCue: runCue)
            }
            return PlanWeek(number: week, theme: PlanCopy.focusWeekThemes[week - 1], note: note, sessions: sessions)
        }
        return CoachingPlan(
            kind: .focus, startDate: date, level: level, headline: PlanCopy.focusHeadline,
            overview: focus.count > 1 ? PlanCopy.focusOverviewTwo : PlanCopy.focusOverviewOne,
            focus: focus, weeks: weeks, refilm: refilm(after: date, conditions: conditions), guidance: PlanCopy.drillGuidance)
    }

    private func maintenancePlan(library: DrillLibrary, level: DrillLevel, date: Date, conditions: RefilmConditions?) -> CoachingPlan {
        let cap = min(Self.maintenanceSessionMinuteCap, Self.sessionMinuteCap(for: level))
        let ladderBuilder = DrillLadder(library: library, flags: flags, level: level, sessionMinuteCap: cap)
        // Session 1 keeps you moving well; session 2 keeps you strong and springy.
        let sessionCategories: [[[DrillCategory]]] = [[[.mobility], [.technique]], [[.strength], [.plyometric]]]

        let weeks: [PlanWeek] = (1...CoachingPlan.weekCount).map { week in
            let sessions: [PlanSession] = (1...Self.maintenanceSessionsPerWeek).map { number in
                let groups = sessionCategories[(number - 1) % sessionCategories.count]
                let drills = ladderBuilder.fitted(groups.compactMap { ladderBuilder.maintenanceDrill(categories: $0, rotation: week - 1) })
                return PlanSession(week: week, number: number, title: PlanCopy.sessionTitle(number), drills: drills.map(PlanDrill.init))
            }
            return PlanWeek(number: week, theme: PlanCopy.maintenanceWeekThemes[week - 1], note: PlanCopy.maintenanceWeekNotes[week - 1], sessions: sessions)
        }
        return CoachingPlan(
            kind: .maintenance, startDate: date, level: level, headline: PlanCopy.maintenanceHeadline,
            overview: PlanCopy.maintenanceOverview, weeks: weeks,
            refilm: refilm(after: date, conditions: conditions), guidance: PlanCopy.drillGuidance)
    }

    private func filmAgainPlan(level: DrillLevel, date: Date, reasons: [ConfidenceReason]) -> CoachingPlan {
        CoachingPlan(kind: .filmAgain, startDate: date, level: level, headline: PlanCopy.filmAgainHeadline,
                     overview: PlanCopy.filmAgainOverview, guidance: FilmingGuidance.tips(for: reasons))
    }

    private func refilm(after date: Date, conditions: RefilmConditions?) -> RefilmReminder {
        RefilmReminder(date: refilmDate(after: date), title: PlanCopy.refilmTitle, message: PlanCopy.refilmMessage,
                       checklist: PlanCopy.refilmChecklist(conditions))
    }
}
