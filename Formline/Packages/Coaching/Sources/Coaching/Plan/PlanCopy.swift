import Core

/// Every fixed string of a plan, in one place so the copy lint can see all of it.
enum PlanCopy {
    static let focusHeadline = "Your three-week plan"
    static let focusOverviewOne = "One cue and a few short drills, two or three times a week. Then film again to see what has really changed."
    static let focusOverviewTwo = "Two things to work on, one cue at a time, with a few short drills two or three times a week. Then film again to see what has really changed."

    static let maintenanceHeadline = "A light plan to keep things ticking over"
    static let maintenanceOverview = "Nothing stands out, so there is nothing to change. Two short sessions a week keep you moving well and feeling springy."

    static let filmAgainHeadline = "Film again before starting a plan"
    static let filmAgainOverview = "This clip did not give enough confident measurements to choose a focus, so there are no drills yet. A clearer clip comes first."

    static let focusWeekThemes = ["Learn the movement", "Build the habit", "Take it into your running"]

    /// The note under a week of a Focus plan. It describes what actually changed from the week before, so it
    /// never announces a new drill that the session does not contain (a short drill list, or a session that is
    /// already at its minute cap, repeats the same drills).
    ///
    /// - Parameters:
    ///   - week: 1…3.
    ///   - drillCount: Drills in each session of this week.
    ///   - addsDrill: True when this week's session has a drill the week before did not.
    static func focusWeekNote(week: Int, drillCount: Int, addsDrill: Bool) -> String {
        guard drillCount > 0 else {
            switch week {
            case ...1: return "This week is about the cue alone. Hold it for short stretches of your easy runs."
            case 2: return "Hold the cue for a few more stretches of your easy runs."
            default: return "The cue moves into your easy runs for longer stretches."
            }
        }
        switch week {
        case ...1:
            return "Go slowly. The aim this week is to feel the movement, not to work hard."
        case 2:
            return addsDrill ? "The same drills plus one more. Stop each drill while it still feels crisp."
                : "The same drills again. Stop each drill while it still feels crisp."
        default:
            return addsDrill ? "A new drill joins, and the cue moves into your easy runs for longer stretches."
                : "The same drills, and the cue moves into your easy runs for longer stretches."
        }
    }

    static let maintenanceWeekThemes = ["Move well", "Keep it varied", "Stay springy"]
    static let maintenanceWeekNotes = [
        "Two easy sessions. None of this should feel like hard work.",
        "The same two sessions with different drills.",
        "One more round, then film again to keep your baseline fresh.",
    ]

    static let drillGuidance = [
        "Do the sessions on easy days or before an easy run, not when you are tired.",
        "Drills should feel easy to moderate. If something hurts, stop.",
        "Leave at least a day between sessions.",
    ]

    static func sessionTitle(_ number: Int) -> String { "Session \(number)" }

    static func runCue(repetitions: Int, secondsEach: Int, headline: String) -> String {
        let duration = secondsEach % 60 == 0 ? (secondsEach == 60 ? "1 minute" : "\(secondsEach / 60) minutes") : "\(secondsEach) seconds"
        return "On your next easy run, think “\(headline)” for \(repetitions) × \(duration). Run normally in between."
    }

    static let refilmTitle = "Film again"
    static let refilmMessage = "Three weeks from the start of this plan, film again the same way: same side, same surface, same speed. That is what lets Formline tell a real change from noise."

    static func refilmChecklist(_ conditions: RefilmConditions?) -> [String] {
        let side: String
        if conditions?.view == .rear {
            side = "Same view: from directly behind"
        } else if conditions?.filmedBothDirections == true {
            // An out-and-back clip shows both sides; naming one of them would be wrong.
            side = "Same sides: run past the camera in both directions again"
        } else if let nearSide = conditions?.nearSide {
            side = "Same side: your \(nearSide.rawValue) side facing the camera"
        } else {
            side = "Same side facing the camera"
        }
        let surface: String
        switch conditions?.environment {
        case .treadmill?: surface = "Same surface: the treadmill"
        case .outdoor?: surface = "Same surface: outdoors, on the same kind of ground"
        case nil: surface = "Same surface"
        }
        return [side, surface, "Same speed as this clip"]
    }
}
