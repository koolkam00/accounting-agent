import Core
import Foundation

/// Checks about the runner in the picture. `framing` is `nil` when nobody is visible.
extension LiveCheckEvaluator {
    /// "only one person". Zero people is `.unknown` here; `runnerVisible` is the check that fails.
    func singlePerson(_ input: LiveCheckInput) -> Verdict {
        if input.peopleCount > 1 { return Verdict(.warn, .severalPeople) }
        return input.peopleCount == 1 ? Verdict(.pass, .onePerson) : Verdict(.unknown, .peopleUnknown)
    }

    /// "runner fully in frame (head and feet inside the margins)". The head top and the shoe soles are estimated
    /// from the nose and the lower ankle; every confident joint must also clear the side margins. A missing head
    /// or missing ankles counts as cut off: that is what it almost always means.
    func runnerInFrame(_ input: LiveCheckInput, framing: RunnerFraming?) -> Verdict {
        guard let framing else { return Verdict(.unknown, .inFrameUnknown) }
        let size = input.frameSize
        let marginX = thresholds.frameMarginShare * size.width
        let marginY = thresholds.frameMarginShare * size.height
        guard framing.head != nil else { return Verdict(.fail, .headCut) }
        guard framing.feet != nil else { return Verdict(.fail, .feetCut) }
        guard let headTop = framing.headTop, let soleBottom = framing.soleBottom else { return Verdict(.fail, .headCut) }
        // Top and bottom first: they name what to fix. Then the sides, for every joint and both estimated ends.
        if headTop.y < marginY { return Verdict(.fail, .headCut) }
        if soleBottom.y > size.height - marginY { return Verdict(.fail, .feetCut) }
        let leftmost = min(framing.minX ?? headTop.x, headTop.x, soleBottom.x)
        let rightmost = max(framing.maxX ?? headTop.x, headTop.x, soleBottom.x)
        if leftmost < marginX || rightmost > size.width - marginX { return Verdict(.fail, .sideCut) }
        return Verdict(.pass, .inFrameOK)
    }

    /// "runner size in frame (ranges per environment)": body height as a share of the picture height.
    func runnerSize(_ input: LiveCheckInput, framing: RunnerFraming?) -> Verdict {
        guard let share = framing?.heightShareOfFrame, share.isFinite else { return Verdict(.unknown, .sizeUnknown) }
        let ranges = thresholds.sizeRanges(for: input.environment)
        if ranges.pass.contains(share) { return Verdict(.pass, .sizeOK) }
        if share < ranges.pass.lowerBound {
            return share >= ranges.usable.lowerBound ? Verdict(.warn, .sizeSlightlySmall) : Verdict(.fail, .sizeTooSmall)
        }
        return share <= ranges.usable.upperBound ? Verdict(.warn, .sizeSlightlyLarge) : Verdict(.fail, .sizeTooLarge)
    }

    /// "camera angle (side view: perpendicular — judged from apparent shoulder and hip separation relative to
    /// torso length)". The rear view's "directly behind" check arrives with rear view [v1.1].
    func cameraAngle(_ input: LiveCheckInput, runnerIsVisible: Bool) -> Verdict {
        guard input.view == .side else { return Verdict(.unknown, .angleNotChecked) }
        guard runnerIsVisible, let pose = input.pose else { return Verdict(.unknown, .angleUnknown) }
        let estimator = PerpendicularityEstimator(minimumJointConfidence: thresholds.minimumJointConfidence)
        guard let estimate = estimator.estimate(pose: pose, gravityDown: input.gravityDown, view: input.view) else {
            return Verdict(.unknown, .angleUnknown)
        }
        switch state(of: estimate.yawDegrees, pass: thresholds.anglePassDegrees, fail: thresholds.angleFailDegrees) {
        case .pass: return Verdict(.pass, .angleOK)
        case .warn: return Verdict(.warn, .angleSlightlyOff)
        default: return Verdict(.fail, .angleOff)
        }
    }

    /// "lens at about hip height": where the hips sit relative to the horizon line of the picture.
    func lensHeight(_ input: LiveCheckInput, runnerIsVisible: Bool) -> Verdict {
        guard runnerIsVisible, let pose = input.pose,
              let offset = LensHeightEstimator.offsetShareOfBodyHeight(
                pose: pose, frameSize: input.frameSize, motion: input.motion, fieldOfViewDegrees: input.fieldOfViewDegrees,
                minimumConfidence: thresholds.minimumJointConfidence,
                maxUncorrectedTiltDegrees: thresholds.lensHeightMaxUncorrectedTiltDegrees)
        else { return Verdict(.unknown, .lensUnknown) }
        switch state(of: abs(offset), pass: thresholds.lensHeightPassShare, fail: thresholds.lensHeightFailShare) {
        case .pass: return Verdict(.pass, .lensOK)
        case .warn: return Verdict(.warn, offset > 0 ? .lensSlightlyHigh : .lensSlightlyLow)
        default: return Verdict(.fail, offset > 0 ? .lensHigh : .lensLow)
        }
    }
}
