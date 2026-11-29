import Core

/// One line of "read this with care" copy. Session warnings and per-metric confidence reasons that say the same
/// thing map to the same kind, so a caveat is never shown twice. Case order is display order.
enum CaveatKind: Int, CaseIterable, Sendable {
    case imported
    case footPointsMissing
    case speedUnknown
    case fewSteps
    case singlePass
    case cameraAngle
    case frameRate
    case contactEstimate
    case tiltUnknown
    case noCalibration
    case scale
    case clothing
    case visibility
    case shoulders
    case hips
    case variability
    case runnerSmall
    case cameraMoved
    case oneDirection
    case otherView

    init(_ warning: AnalysisWarning) {
        switch warning {
        case .footModelUnavailable: self = .footPointsMissing
        case .importedClip: self = .imported
        case .speedUnknown: self = .speedUnknown
        case .fewValidSteps: self = .fewSteps
        case .gravityUnknown: self = .tiltUnknown
        case .noStandingCalibration: self = .noCalibration
        case .singlePass: self = .singlePass
        }
    }

    init(_ reason: ConfidenceReason) {
        switch reason {
        case .looseClothingHip: self = .clothing
        case .fewSteps: self = .fewSteps
        case .lowFps: self = .frameRate
        case .noFootModel: self = .footPointsMissing
        case .poorPerpendicularity: self = .cameraAngle
        case .importedClip: self = .imported
        case .speedUnknown: self = .speedUnknown
        case .lowKeypointConfidence: self = .visibility
        case .lowShoulderConfidence: self = .shoulders
        case .lowHipConfidence: self = .hips
        case .highStepVariability: self = .variability
        case .scaleUncertain: self = .scale
        case .runnerTooSmall: self = .runnerSmall
        case .unsteadyCamera: self = .cameraMoved
        case .gravityUnknown: self = .tiltUnknown
        case .contactTimeEstimate: self = .contactEstimate
        case .singleDirection: self = .oneDirection
        case .noStandingCalibration: self = .noCalibration
        case .viewCannotSeeMetric: self = .otherView
        }
    }

    var text: String {
        switch self {
        case .imported: "This clip was imported, so the filming checks did not run. Read the numbers with more caution."
        case .footPointsMissing: "Heel and toe points were not available, so foot landing distance and contact time are rougher and foot strike is not reported."
        case .speedUnknown: "Your speed could not be measured, so cadence and contact time were compared with the range for a moderate pace."
        case .fewSteps: "Only a few clean steps were found, so the numbers are less steady."
        case .singlePass: "You passed the camera once, so everything here comes from a few steps on one side."
        case .cameraAngle: "The camera was not square to your path, which skews angles and distances."
        case .frameRate: "The frame rate was low for timing measurements."
        case .contactEstimate: "Ground contact time is only a rough estimate at this frame rate."
        case .tiltUnknown: "The tilt of the phone was not recorded, so angles assume a level picture."
        case .noCalibration: "There was no standing step before the run, so distances are rougher."
        case .scale: "The size reference was uncertain, so distances are rougher."
        case .clothing: "Loose clothing made your hips harder to find."
        case .visibility: "Parts of your body were hard to see in some frames."
        case .shoulders: "Your shoulders were hard to see, which affects trunk lean."
        case .hips: "Your hips were hard to see in some frames."
        case .variability: "Your steps varied a lot within the clip."
        case .runnerSmall: "You were small in the frame, which blurs the detail."
        case .cameraMoved: "The camera moved during the clip."
        case .oneDirection: "You were filmed in one direction only, so left/right differences are not reported."
        case .otherView: "Some measurements need a different camera view."
        }
    }
}

enum CaveatCopy {
    /// Session warnings first, then the confidence reasons carried by the most metrics, without repeats.
    static func caveats(warnings: [AnalysisWarning], reasons: [ConfidenceReason], limit: Int) -> [String] {
        var kinds: [CaveatKind] = []
        let warned = Set(warnings.map(CaveatKind.init))
        kinds += CaveatKind.allCases.filter(warned.contains)

        var counts: [CaveatKind: Int] = [:]
        for reason in reasons { counts[CaveatKind(reason), default: 0] += 1 }
        let ranked = counts.keys.sorted { (counts[$0] ?? 0, -$0.rawValue) > (counts[$1] ?? 0, -$1.rawValue) }
        for kind in ranked where !kinds.contains(kind) { kinds.append(kind) }

        return kinds.prefix(max(0, limit)).map(\.text)
    }

    static func text(for issue: ComparabilityIssue) -> String {
        switch issue {
        case .differentView: "the camera view was different"
        case .differentEnvironment: "one was on a treadmill and the other outdoors"
        case .differentNearSide: "a different side faced the camera"
        case .speedDiffers: "the running speed was different"
        case .frameRateTierDiffers: "the frame rate was different"
        case .importedClip: "one clip was imported instead of filmed in Formline"
        case .perpendicularityDiffers: "the camera angle to your path was different"
        case .analysisVersionDiffers: "the two were analysed with different versions of Formline"
        case .speedUnknown: "speed could not be measured in one of them"
        }
    }

    /// "a", "a and b", "a, b and c".
    static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        guard items.count > 1 else { return last }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}
