import Core
import Foundation

/// What a plan is for. It follows the session's `FocusState`.
public enum PlanKind: String, Codable, Sendable, CaseIterable {
    /// Drills and a cue for one or two Focus items.
    case focus
    /// Nothing stands out: a light plan that changes nothing.
    case maintenance
    /// Not enough confidence to choose a Focus: no drills, only guidance for filming again.
    case filmAgain
}

/// A drill as it appears inside a plan session.
public struct PlanDrill: Codable, Sendable, Equatable, Identifiable {
    /// `Drill.id` in the library, for looking up steps and media.
    public var drillID: String
    /// The drill's display name.
    public var title: String
    /// For example "3 × 20 m".
    public var dosage: String
    /// Time for the whole dosage, including rests.
    public var minutes: Int
    /// How demanding the drill is.
    public var level: DrillLevel
    /// What to think about while doing the drill.
    public var cue: String

    /// Creates a plan drill from its parts.
    public init(drillID: String, title: String, dosage: String, minutes: Int, level: DrillLevel, cue: String) {
        self.drillID = drillID
        self.title = title
        self.dosage = dosage
        self.minutes = minutes
        self.level = level
        self.cue = cue
    }

    /// The plan entry for a library drill.
    public init(_ drill: Drill) {
        self.init(drillID: drill.id, title: drill.title, dosage: drill.dosage, minutes: drill.minutes, level: drill.level, cue: drill.cue)
    }

    /// The drill id; a drill appears at most once in a session.
    public var id: String { drillID }
}

/// Carrying the cue into ordinary running. It happens inside a run the runner was doing anyway,
/// so it adds no time to the session.
public struct RunCuePractice: Codable, Sendable, Equatable {
    /// How many times to hold the cue during the run.
    public var repetitions: Int
    /// How long to hold the cue each time.
    public var secondsEach: Int
    /// Headline of the cue to hold.
    public var cueHeadline: String
    /// Ready-to-show sentence.
    public var text: String

    /// Creates a run-cue block.
    public init(repetitions: Int, secondsEach: Int, cueHeadline: String, text: String) {
        self.repetitions = repetitions
        self.secondsEach = secondsEach
        self.cueHeadline = cueHeadline
        self.text = text
    }

    /// Total time holding the cue.
    public var totalSeconds: Int { repetitions * secondsEach }
}

/// One short session: a few drills, plus (in Focus plans) a cue to hold during an easy run.
public struct PlanSession: Codable, Sendable, Equatable, Identifiable {
    /// 1…3.
    public var week: Int
    /// 1-based within the week.
    public var number: Int
    /// For example "Session 1".
    public var title: String
    /// The drills, in the order to do them. Their minutes add up to at most the level's session cap.
    public var drills: [PlanDrill]
    /// `nil` in maintenance plans, where there is nothing to change.
    public var runCue: RunCuePractice?

    /// Creates a session.
    public init(week: Int, number: Int, title: String, drills: [PlanDrill], runCue: RunCuePractice? = nil) {
        self.week = week
        self.number = number
        self.title = title
        self.drills = drills
        self.runCue = runCue
    }

    /// Unique within a plan, e.g. "week2-session1".
    public var id: String { "week\(week)-session\(number)" }
    /// Minutes of drill work.
    public var totalMinutes: Int { drills.reduce(0) { $0 + $1.minutes } }
}

/// One week of a plan: two or three identical sessions, so drills are learned by repetition.
public struct PlanWeek: Codable, Sendable, Equatable, Identifiable {
    /// 1…3.
    public var number: Int
    /// Short title of the week, e.g. "Learn the movement".
    public var theme: String
    /// One or two sentences on what changes this week. It describes the sessions as they really are.
    public var note: String
    /// Two or three sessions.
    public var sessions: [PlanSession]

    /// Creates a week.
    public init(number: Int, theme: String, note: String, sessions: [PlanSession]) {
        self.number = number
        self.theme = theme
        self.note = note
        self.sessions = sessions
    }

    /// The week number.
    public var id: Int { number }
    /// Minutes of drill work across the week's sessions.
    public var totalMinutes: Int { sessions.reduce(0) { $0 + $1.totalMinutes } }
}

/// When to film again, and how: the same way as last time, so the two sessions are comparable.
public struct RefilmReminder: Codable, Sendable, Equatable {
    /// Exactly 21 calendar days after the plan date.
    public var date: Date
    /// Short title of the reminder.
    public var title: String
    /// What to do and why: film the same way so the two sessions can be compared.
    public var message: String
    /// Same side, same surface, same speed.
    public var checklist: [String]

    /// Creates a reminder.
    public init(date: Date, title: String, message: String, checklist: [String]) {
        self.date = date
        self.title = title
        self.message = message
        self.checklist = checklist
    }
}

/// A Focus item together with the cue the plan uses for it.
public struct PlanFocus: Codable, Sendable, Equatable, Identifiable {
    /// The Focus item from the analysis.
    public var item: FocusItem
    /// The cue for it, with the runner's own numbers filled in.
    public var cue: Cue

    /// Pairs a Focus item with its cue.
    public init(item: FocusItem, cue: Cue) {
        self.item = item
        self.cue = cue
    }

    /// The Focus metric.
    public var id: MetricID { item.metric }
}

/// Three weeks of short sessions built around the Focus, ending with a re-film.
public struct CoachingPlan: Codable, Sendable, Equatable {
    /// A plan lasts three weeks.
    public static let weekCount = 3
    /// The re-film date is this many calendar days after the plan date.
    public static let refilmAfterDays = 21

    /// Focus, maintenance or film-again.
    public var kind: PlanKind
    /// The plan date passed to the generator.
    public var startDate: Date
    /// The level the plan was built for.
    public var level: DrillLevel
    /// Title of the plan.
    public var headline: String
    /// One or two sentences on what the plan is.
    public var overview: String
    /// At most two. Empty for maintenance and film-again plans.
    public var focus: [PlanFocus]
    /// Three weeks, or none for a film-again plan.
    public var weeks: [PlanWeek]
    /// `nil` for a film-again plan: there the advice is to film again now, not in three weeks.
    public var refilm: RefilmReminder?
    /// General notes; for a film-again plan, how to get a clearer clip.
    public var guidance: [String]

    /// Creates a plan from its parts. `PlanGenerator` is the usual way to get one.
    public init(kind: PlanKind, startDate: Date, level: DrillLevel, headline: String, overview: String,
                focus: [PlanFocus] = [], weeks: [PlanWeek] = [], refilm: RefilmReminder? = nil, guidance: [String] = []) {
        self.kind = kind
        self.startDate = startDate
        self.level = level
        self.headline = headline
        self.overview = overview
        self.focus = focus
        self.weeks = weeks
        self.refilm = refilm
        self.guidance = guidance
    }

    /// Every session of every week, in order.
    public var sessions: [PlanSession] { weeks.flatMap(\.sessions) }

    /// Every string a runner can read in this plan, for the copy lint.
    public var allStrings: [String] {
        var strings = [headline, overview] + guidance + focus.flatMap(\.cue.allStrings)
        for week in weeks {
            strings += [week.theme, week.note]
            for session in week.sessions {
                strings.append(session.title)
                strings += session.drills.flatMap { [$0.title, $0.dosage, $0.cue] }
                if let runCue = session.runCue { strings += [runCue.cueHeadline, runCue.text] }
            }
        }
        if let refilm { strings += [refilm.title, refilm.message] + refilm.checklist }
        return strings
    }
}
