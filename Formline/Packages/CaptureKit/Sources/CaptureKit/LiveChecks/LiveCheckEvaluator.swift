import Core
import Foundation

/// Turns one `LiveCheckInput` into the verdict of every live gate that applies.
///
/// Pure and stateless: the same input always gives the same results. Holding a verdict for a moment before
/// acting on it is `ReadinessDebouncer`'s job.
///
/// Which checks apply: all of them, except `treadmillSpeedEntered` outdoors. A framing check that cannot be
/// judged because nobody is in the picture reports `.unknown`; `runnerVisible` is then the one that fails.
public struct LiveCheckEvaluator: Sendable, Equatable {
    public var thresholds: LiveCheckThresholds
    /// Replaces `LiveCheckID.defaultSeverity` for the listed checks.
    public var severityOverrides: [LiveCheckID: LiveCheckSeverity]

    public init(thresholds: LiveCheckThresholds = LiveCheckThresholds(), severityOverrides: [LiveCheckID: LiveCheckSeverity] = [:]) {
        self.thresholds = thresholds
        self.severityOverrides = severityOverrides
    }

    /// The checks that apply to an environment, in `LiveCheckID.allCases` order.
    public static func applicableChecks(for environment: CaptureEnvironment) -> [LiveCheckID] {
        LiveCheckID.allCases.filter { $0 != .treadmillSpeedEntered || environment == .treadmill }
    }

    public func severity(of id: LiveCheckID) -> LiveCheckSeverity {
        severityOverrides[id] ?? id.defaultSeverity
    }

    /// One result per applicable check, in `LiveCheckID.allCases` order.
    public func evaluate(_ input: LiveCheckInput) -> [LiveCheckResult] {
        let framing = input.pose.map {
            RunnerFraming.measure(pose: $0, frameSize: input.frameSize, gravityDown: input.gravityDown,
                                  minimumConfidence: thresholds.minimumJointConfidence)
        }
        let runnerIsVisible = (framing?.confidentJointCount ?? 0) >= thresholds.minimumVisibleJoints
        return Self.applicableChecks(for: input.environment).map { id in
            let verdict = verdict(for: id, input: input, framing: runnerIsVisible ? framing : nil, runnerIsVisible: runnerIsVisible)
            return LiveCheckResult(id: id, state: verdict.state, severity: severity(of: id),
                                   message: verdict.wording.message, hint: verdict.wording.hint)
        }
    }

    /// A check's state and the words that go with it.
    struct Verdict: Equatable {
        var state: LiveCheckState
        var wording: LiveCheckWording

        init(_ state: LiveCheckState, _ wording: LiveCheckWording) {
            self.state = state
            self.wording = wording
        }
    }

    func verdict(for id: LiveCheckID, input: LiveCheckInput, framing: RunnerFraming?, runnerIsVisible: Bool) -> Verdict {
        switch id {
        case .heightEntered: heightEntered(input)
        case .treadmillSpeedEntered: treadmillSpeedEntered(input)
        case .storage: storage(input)
        case .thermalState: thermalState(input)
        case .frameRate: frameRate(input)
        case .phoneSteady: phoneSteady(input)
        case .phoneLevel: phoneLevel(input)
        case .shutterSpeed: shutterSpeed(input)
        case .runnerVisible: Verdict(runnerIsVisible ? .pass : .fail, runnerIsVisible ? .runnerSeen : .runnerNotSeen)
        case .singlePerson: singlePerson(input)
        case .runnerInFrame: runnerInFrame(input, framing: framing)
        case .runnerSize: runnerSize(input, framing: framing)
        case .cameraAngle: cameraAngle(input, runnerIsVisible: runnerIsVisible)
        case .lensHeight: lensHeight(input, runnerIsVisible: runnerIsVisible)
        }
    }

    // MARK: What the runner types in

    /// "height entered": the scale (pixels → metres) comes from the runner's height.
    func heightEntered(_ input: LiveCheckInput) -> Verdict {
        guard let height = input.runnerHeightCm, height.isFinite, height > 0 else { return Verdict(.fail, .heightMissing) }
        return thresholds.plausibleHeightCm.contains(height) ? Verdict(.pass, .heightOK) : Verdict(.fail, .heightImplausible)
    }

    /// "treadmill speed entered (treadmill only)": on a belt the camera cannot see how fast the runner goes.
    func treadmillSpeedEntered(_ input: LiveCheckInput) -> Verdict {
        guard let speed = input.treadmillSpeedMetersPerSecond, speed.isFinite, speed > 0 else { return Verdict(.fail, .beltSpeedMissing) }
        return thresholds.plausibleTreadmillSpeed.contains(speed) ? Verdict(.pass, .beltSpeedOK) : Verdict(.fail, .beltSpeedImplausible)
    }
}
