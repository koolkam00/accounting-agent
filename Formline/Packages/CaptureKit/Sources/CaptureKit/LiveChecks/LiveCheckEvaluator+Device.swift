import Core
import Foundation

/// Checks about the phone itself.
extension LiveCheckEvaluator {
    func storage(_ input: LiveCheckInput) -> Verdict {
        guard let free = input.freeDiskBytes else { return Verdict(.unknown, .storageUnknown) }
        if free < thresholds.storageFailBytes { return Verdict(.fail, .storageFull) }
        if free < thresholds.storageWarnBytes { return Verdict(.warn, .storageLow) }
        return Verdict(.pass, .storageOK)
    }

    func thermalState(_ input: LiveCheckInput) -> Verdict {
        switch input.thermalState {
        case nil: Verdict(.unknown, .thermalUnknown)
        case .nominal?, .fair?: Verdict(.pass, .thermalOK)
        case .serious?: Verdict(.warn, .thermalWarm)
        case .critical?: Verdict(.fail, .thermalHot)
        }
    }

    /// "frame rate (≥ 120 pass, 60 warn, lower fail)". Tiers tolerate nominal rates such as 119.88 (`FPSTier`).
    func frameRate(_ input: LiveCheckInput) -> Verdict {
        guard let fps = input.selectedFrameRate, fps.isFinite, fps > 0 else { return Verdict(.unknown, .frameRateUnknown) }
        let tier = FPSTier(fps: fps)
        if tier >= thresholds.frameRatePassTier { return Verdict(.pass, .frameRateHigh) }
        if tier >= thresholds.frameRateWarnTier { return Verdict(.warn, .frameRateSixty) }
        return Verdict(.fail, .frameRateLow)
    }

    func phoneSteady(_ input: LiveCheckInput) -> Verdict {
        guard let steadiness = input.motion?.steadiness, steadiness.isFinite else { return Verdict(.unknown, .steadyUnknown) }
        if steadiness >= thresholds.steadyPassScore { return Verdict(.pass, .steadyOK) }
        if steadiness >= thresholds.steadyFailScore { return Verdict(.warn, .steadySlight) }
        return Verdict(.fail, .steadyMoving)
    }

    /// Level means both small roll (picture turned about the lens axis) and small tilt (lens looking up or down).
    /// The worse of the two decides the state; when both are off, tilt is named because gravity cannot fix it later.
    func phoneLevel(_ input: LiveCheckInput) -> Verdict {
        guard let motion = input.motion else { return Verdict(.unknown, .levelUnknown) }
        guard let roll = motion.rollDegrees, motion.gravityDown != nil else { return Verdict(.fail, .levelFlat) }
        let tilt = motion.tiltDegrees
        let tiltState = state(of: abs(tilt), pass: thresholds.levelPassTiltDegrees, fail: thresholds.levelFailTiltDegrees)
        let rollState = state(of: abs(roll), pass: thresholds.levelPassRollDegrees, fail: thresholds.levelFailRollDegrees)
        switch (tiltState, rollState) {
        case (.fail, _): return Verdict(.fail, tilt > 0 ? .levelUp : .levelDown)
        case (_, .fail): return Verdict(.fail, .levelRolled)
        case (.warn, _): return Verdict(.warn, tilt > 0 ? .levelUpSlight : .levelDownSlight)
        case (_, .warn): return Verdict(.warn, .levelRolledSlight)
        default: return Verdict(.pass, .levelOK)
        }
    }

    /// "shutter fast enough for sharp limbs / light": a slow shutter smears the feet; a very high ISO means the
    /// picture is noisy even when the shutter is fast.
    func shutterSpeed(_ input: LiveCheckInput) -> Verdict {
        guard let exposure = input.exposureDurationSeconds, exposure.isFinite, exposure > 0 else { return Verdict(.unknown, .lightUnknown) }
        // A hair of slack so that an exposure reported as 0.0020000001 s still counts as 1/500 s.
        let slack = 1.000_001
        if exposure > thresholds.shutterFailSeconds * slack { return Verdict(.fail, .lightTooDim) }
        if exposure > thresholds.shutterPassSeconds * slack { return Verdict(.warn, .lightDim) }
        if let iso = input.iso, iso > thresholds.isoWarnLevel { return Verdict(.warn, .lightDim) }
        return Verdict(.pass, .lightOK)
    }

    /// `pass` up to and including `pass`, `fail` strictly beyond `fail`, `warn` in between.
    func state(of magnitude: Double, pass: Double, fail: Double) -> LiveCheckState {
        if magnitude <= pass { return .pass }
        return magnitude > fail ? .fail : .warn
    }
}
