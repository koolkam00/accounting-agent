import Core
import Foundation

extension MetricCopy {
    /// One plain line per confidence reason (spec §4.7: "map each to plain copy").
    public static func text(for reason: ConfidenceReason) -> String {
        switch reason {
        case .looseClothingHip: "Loose clothing made your hip position hard to pin down."
        case .fewSteps: "Only a few clean steps were in view."
        case .lowFps: "The frame rate was too low to measure this precisely."
        case .noFootModel: "Heel and toe points were not available, so the ankle was used instead."
        case .poorPerpendicularity: "The camera was not square to your direction of travel."
        case .importedClip: "The clip was imported, so the live filming checks did not run."
        case .speedUnknown: "Your speed is not known, so the range for an easy pace was used."
        case .lowKeypointConfidence: "Parts of your body were hard to see in the key frames."
        case .lowShoulderConfidence: "Your shoulders were hard to see."
        case .lowHipConfidence: "Your hips were hard to see."
        case .highStepVariability: "The measurement varied a lot from step to step."
        case .scaleUncertain: "The size of things in the picture could not be pinned down, so distances are less certain."
        case .runnerTooSmall: "You were small in the frame."
        case .unsteadyCamera: "The camera moved while filming."
        case .gravityUnknown: "The phone's tilt was not recorded, so upright had to be taken from the picture."
        case .contactTimeEstimate: "At this frame rate contact time can only be estimated."
        case .singleDirection: "Only one direction was filmed. Comparing left and right needs both."
        case .noStandingCalibration: "The standing calibration was missing."
        case .viewCannotSeeMetric: "This camera view cannot see this measurement."
        }
    }

    /// Why two sessions cannot be compared, or should be compared with care.
    public static func text(for issue: ComparabilityIssue) -> String {
        switch issue {
        case .differentView: "The two clips were filmed from different views."
        case .differentEnvironment: "One clip is on a treadmill and the other is outdoors."
        case .differentNearSide: "The clips show different sides of your body."
        case .speedDiffers: "Your speed differs by more than 10 % between the clips."
        case .frameRateTierDiffers: "The clips were filmed at different frame rates."
        case .importedClip: "One of the clips was imported, so the live filming checks did not run."
        case .perpendicularityDiffers: "The camera angle differs between the clips."
        case .analysisVersionDiffers: "The clips were analysed with different versions of Formline."
        case .speedUnknown: "Speed is unknown for one of the clips."
        }
    }

    /// Why the app declined to report anything, and what to do about it. The app refuses rather than guesses.
    public static func message(for refusal: RefusalReason) -> String {
        switch refusal {
        case .noRunnerDetected: "We could not find a runner in this clip. Film with your whole body in the frame."
        case .tooFewSteps: "There were too few clean steps to measure. Film a few more seconds of steady running."
        case .clipTooShort: "The clip is too short. About 10 seconds of running works best."
        case .runnerTooSmall: "You are too small in the frame to measure. Move the phone closer so your body fills more of the picture."
        case .poorKeypointConfidence: "The picture was not clear enough to follow your joints. Try better light and closer-fitting clothes."
        case .viewDoesNotMatch: "This does not look like the view that was chosen. Film from the side, square to your direction of travel."
        case .frameRateTooLow: "The frame rate is too low to measure running. Film at 60 frames per second or more."
        case .heightMissing: "Your height is needed to turn the picture into distances. Add it in your profile and analyse again."
        }
    }

    /// Heading above the refusal messages.
    public static let refusalTitle = "We can't measure this clip"

    /// Non-fatal notes shown with a result.
    public static func message(for warning: AnalysisWarning) -> String {
        switch warning {
        case .footModelUnavailable: "Heel and toe tracking is not available, so foot measurements use the ankle and are less certain."
        case .importedClip: "This clip was imported, so the live filming checks did not run and confidence is lower."
        case .speedUnknown: "Your speed is unknown, so cadence and contact time are compared with the range for an easy pace."
        case .fewValidSteps: "Only a few clean steps were found, so confidence is lower."
        case .gravityUnknown: "The phone's tilt was not recorded, so lean and landing angles are less certain."
        case .noStandingCalibration: "There was no standing calibration, so distances and the foot strike angle are less certain."
        case .singlePass: "Only one pass was filmed. Filming out and back shows both sides of your body."
        }
    }

    /// Every string in `MetricCopy`, for the copy lint.
    public static var allStrings: [String] {
        var strings: [String] = [
            noVerdict, cadenceEvidence, cadenceNoUniversalTarget, footStrikeNoCorrectPattern, smallestRealChange,
            pronationRowTitle, pronationRowBody, painBanner, refusalTitle,
        ]
        for metric in MetricID.allCases {
            strings.append(title(for: metric))
            strings.append(plainExplanation(for: metric))
            for direction in FocusDirection.allCases {
                if let headline = focusHeadline(for: metric, direction: direction) { strings.append(headline) }
            }
        }
        for tier in ConfidenceTier.allCases { strings += [label(for: tier), explanation(for: tier)] }
        for status in BandStatus.allCases {
            strings += [label(for: status), label(for: status, source: .personal), shortLabel(for: status)]
        }
        for verdict in ComparisonVerdict.allCases { strings += [label(for: verdict), explanation(for: verdict)] }
        for pattern in FootStrikePattern.allCases { strings.append(label(for: pattern)) }
        for state in FocusState.allCases { strings += [label(for: state), explanation(for: state)] }
        for grade in EvidenceGrade.allCases { strings.append(meaning(of: grade)) }
        for convention in AngleConvention.allCases { strings.append(note(for: convention)) }
        for reason in ConfidenceReason.allCases { strings.append(text(for: reason)) }
        for issue in ComparabilityIssue.allCases { strings.append(text(for: issue)) }
        for refusal in RefusalReason.allCases { strings.append(message(for: refusal)) }
        for warning in AnalysisWarning.allCases { strings.append(message(for: warning)) }
        let annotations: [MetricAnnotation] = [
            .footStrike(.rearfoot), .footStrike(.midfoot), .footStrike(.forefoot), .estimatePlusMinus(17), .ankleFallback,
            .flaggedOverstride, .reaching, .stiffLanding, .backwardLean, .crossover, .defaultSpeedBand,
        ]
        for annotation in annotations { strings.append(text(for: annotation)) }
        return strings
    }
}
