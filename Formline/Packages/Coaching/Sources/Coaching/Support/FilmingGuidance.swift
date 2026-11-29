import Core

/// What to do differently next time, for each reason confidence was reduced. Shown when the app declines to
/// pick a Focus, so the runner knows how to get a clip it can read.
public enum FilmingGuidance {
    /// Always-true basics, used when no specific reason is known.
    public static let basics: [String] = [
        "Film from the side with the phone at hip height and square to your path.",
        "Keep your whole body in the frame, from head to feet.",
        "Use bright, even light and close-fitting clothes so your hips and knees are easy to see.",
        "Run past at your normal easy speed, or film about ten seconds on a treadmill.",
    ]

    /// One actionable tip, or `nil` when the runner cannot do anything about the reason.
    public static func tip(for reason: ConfidenceReason) -> String? {
        switch reason {
        case .looseClothingHip, .lowHipConfidence:
            "Wear closer-fitting shorts, or tuck in a loose top, so your hips are easy to see."
        case .fewSteps:
            "Give the camera more steps: a longer run past, or a longer clip on the treadmill."
        case .lowFps, .contactTimeEstimate:
            "Switch the camera to a higher frame rate if your phone offers one."
        case .poorPerpendicularity:
            "Set the phone square to your path so you cross the frame side-on."
        case .importedClip, .gravityUnknown:
            "Film inside Formline so the live checks can help you set up."
        case .speedUnknown:
            "Enter your belt speed on a treadmill, or do the standing step outdoors, so your speed can be measured."
        case .lowKeypointConfidence:
            "Film in brighter, even light against a plain background."
        case .lowShoulderConfidence:
            "Keep your shoulders and arms clear of bags and loose layers."
        case .highStepVariability:
            "Run at a steady, even speed through the frame."
        case .scaleUncertain, .noStandingCalibration:
            "Do the standing step before you run so distances can be measured."
        case .runnerTooSmall:
            "Move the phone closer so you fill more of the frame."
        case .unsteadyCamera:
            "Prop the phone on something solid or use a tripod."
        case .singleDirection:
            "Run past the camera in both directions."
        case .noFootModel, .viewCannotSeeMetric:
            nil
        }
    }

    /// Up to `limit` tips: reason-specific ones first (in `ConfidenceReason` order, without repeats),
    /// then the basics.
    public static func tips(for reasons: [ConfidenceReason], limit: Int = 4) -> [String] {
        let wanted = Set(reasons)
        var tips: [String] = []
        for reason in ConfidenceReason.allCases where wanted.contains(reason) {
            if let tip = tip(for: reason), !tips.contains(tip) { tips.append(tip) }
        }
        for basic in basics where !tips.contains(basic) { tips.append(basic) }
        return Array(tips.prefix(max(0, limit)))
    }
}
