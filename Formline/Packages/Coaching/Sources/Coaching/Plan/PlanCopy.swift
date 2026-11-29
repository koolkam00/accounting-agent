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
    static let focusWeekNotes = [
        "Go slowly. The aim this week is to feel the movement, not to work hard.",
        "The same drills plus one more. Stop each drill while it still feels crisp.",
        "A new drill joins, and the cue moves into your easy runs for longer stretches.",
    ]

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
        switch (conditions?.view, conditions?.nearSide) {
        case (.rear?, _): side = "Same view: from directly behind"
        case (_, let nearSide?): side = "Same side: your \(nearSide.rawValue) side facing the camera"
        default: side = "Same side facing the camera"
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
