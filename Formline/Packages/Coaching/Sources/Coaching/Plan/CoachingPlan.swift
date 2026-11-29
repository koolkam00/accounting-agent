import Core
import Foundation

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
    public var drillID: String
    public var title: String
    public var dosage: String
    public var minutes: Int
    public var level: DrillLevel
    public var cue: String

    public init(drillID: String, title: String, dosage: String, minutes: Int, level: DrillLevel, cue: String) {
        self.drillID = drillID
        self.title = title
        self.dosage = dosage
        self.minutes = minutes
        self.level = level
        self.cue = cue
    }

    public init(_ drill: Drill) {
        self.init(drillID: drill.id, title: drill.title, dosage: drill.dosage, minutes: drill.minutes, level: drill.level, cue: drill.cue)
    }

    public var id: String { drillID }
}

/// Carrying the cue into ordinary running. It happens inside a run the runner was doing anyway,
/// so it adds no time to the session.
public struct RunCuePractice: Codable, Sendable, Equatable {
    public var repetitions: Int
    public var secondsEach: Int
    /// Headline of the cue to hold.
    public var cueHeadline: String
    /// Ready-to-show sentence.
    public var text: String

    public init(repetitions: Int, secondsEach: Int, cueHeadline: String, text: String) {
        self.repetitions = repetitions
        self.secondsEach = secondsEach
        self.cueHeadline = cueHeadline
        self.text = text
    }

    public var totalSeconds: Int { repetitions * secondsEach }
}

public struct PlanSession: Codable, Sendable, Equatable, Identifiable {
    /// 1…3.
    public var week: Int
    /// 1-based within the week.
    public var number: Int
    public var title: String
    public var drills: [PlanDrill]
    public var runCue: RunCuePractice?

    public init(week: Int, number: Int, title: String, drills: [PlanDrill], runCue: RunCuePractice? = nil) {
        self.week = week
        self.number = number
        self.title = title
        self.drills = drills
        self.runCue = runCue
    }

    public var id: String { "week\(week)-session\(number)" }
    /// Minutes of drill work.
    public var totalMinutes: Int { drills.reduce(0) { $0 + $1.minutes } }
}

public struct PlanWeek: Codable, Sendable, Equatable, Identifiable {
    /// 1…3.
    public var number: Int
    public var theme: String
    public var note: String
    public var sessions: [PlanSession]

    public init(number: Int, theme: String, note: String, sessions: [PlanSession]) {
        self.number = number
        self.theme = theme
        self.note = note
        self.sessions = sessions
    }

    public var id: Int { number }
    public var totalMinutes: Int { sessions.reduce(0) { $0 + $1.totalMinutes } }
}

/// When to film again, and how: the same way as last time, so the two sessions are comparable.
public struct RefilmReminder: Codable, Sendable, Equatable {
    /// Exactly 21 calendar days after the plan date.
    public var date: Date
    public var title: String
    public var message: String
    /// Same side, same surface, same speed.
    public var checklist: [String]

    public init(date: Date, title: String, message: String, checklist: [String]) {
        self.date = date
        self.title = title
        self.message = message
        self.checklist = checklist
    }
}

public struct PlanFocus: Codable, Sendable, Equatable, Identifiable {
    public var item: FocusItem
    public var cue: Cue

    public init(item: FocusItem, cue: Cue) {
        self.item = item
        self.cue = cue
    }

    public var id: MetricID { item.metric }
}

/// Three weeks of short sessions built around the Focus, ending with a re-film.
public struct CoachingPlan: Codable, Sendable, Equatable {
    public static let weekCount = 3
    public static let refilmAfterDays = 21

    public var kind: PlanKind
    public var startDate: Date
    public var level: DrillLevel
    public var headline: String
    public var overview: String
    /// At most two. Empty for maintenance and film-again plans.
    public var focus: [PlanFocus]
    /// Three weeks, or none for a film-again plan.
    public var weeks: [PlanWeek]
    /// `nil` for a film-again plan: there the advice is to film again now, not in three weeks.
    public var refilm: RefilmReminder?
    /// General notes; for a film-again plan, how to get a clearer clip.
    public var guidance: [String]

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
