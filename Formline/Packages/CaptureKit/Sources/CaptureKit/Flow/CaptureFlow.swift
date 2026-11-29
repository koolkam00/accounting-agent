import Core
import Foundation

/// The capture state machine: a value type, event in → state and effects out. It owns no camera, no clock and no
/// recorder; whoever drives it (`CaptureCoordinator`) carries out the effects.
///
/// Recording stops by itself: on a treadmill after `treadmillTargetDurationSeconds`; outdoors after
/// `outdoorPassTarget` passes or `outdoorTimeLimitSeconds`. No transition has an effect that shows a store or
/// asks for payment: `CaptureEffect` has no such case.
public struct CaptureFlow: Sendable, Equatable {
    public let configuration: CaptureFlowConfiguration
    public private(set) var state: CaptureFlowState = .setup
    /// The standing calibration, from `armed` onwards.
    public private(set) var calibration: StandingCalibration?
    /// Seconds until recording starts; only while `armed`.
    public private(set) var countdownRemaining: TimeInterval?
    /// Seconds recorded so far; frozen at its final value in `reviewing`.
    public private(set) var recordingElapsed: TimeInterval = 0
    /// Outdoor passes filmed so far.
    public private(set) var passesCompleted = 0
    /// Why the recording stopped; only in `reviewing`.
    public private(set) var stopReason: CaptureStopReason?

    /// Slack when comparing accumulated tick time with a limit, seconds: 2400 ticks of 1/240 s must add up to 10 s.
    static let clockSlack = 1e-9

    public init(configuration: CaptureFlowConfiguration) {
        self.configuration = configuration
    }

    /// The outcome of one event.
    public struct Transition: Sendable, Equatable {
        public var flow: CaptureFlow
        public var effects: [CaptureEffect]
        /// False when the event means nothing in the current state: the flow is returned unchanged with no effects.
        public var wasHandled: Bool
    }

    /// Applies an event and returns what to do. Ignored events return no effects and change nothing.
    @discardableResult
    public mutating func handle(_ event: CaptureEvent) -> [CaptureEffect] {
        let transition = applying(event)
        self = transition.flow
        return transition.effects
    }

    /// The pure form of `handle`: the flow after `event`, without mutating this one.
    public func applying(_ event: CaptureEvent) -> Transition {
        var next = self
        guard let effects = next.reduce(event) else { return Transition(flow: self, effects: [], wasHandled: false) }
        return Transition(flow: next, effects: effects, wasHandled: true)
    }

    /// Whole seconds left on the countdown, rounded up; `nil` unless armed.
    public var countdownSeconds: Int? {
        guard state == .armed, let countdownRemaining else { return nil }
        return max(0, Int(countdownRemaining.rounded(.up)))
    }

    // MARK: - Transitions

    /// Returns the effects, or `nil` when the event is ignored in this state.
    private mutating func reduce(_ event: CaptureEvent) -> [CaptureEffect]? {
        switch (state, event) {
        // Leaving, from anywhere.
        case (.cancelled, _):
            return nil
        case (.setup, .cancel), (.failed, .cancel):
            return finish(.cancelled, effects: [])
        case (.checking, .cancel), (.calibrating, .cancel), (.armed, .cancel):
            return finish(.cancelled, effects: [.stopSensors])
        case (.recording, .cancel):
            return finish(.cancelled, effects: [.discardRecording, .stopSensors])
        case (.reviewing, .cancel):
            return finish(.cancelled, effects: [.discardRecording])

        // Failing, from any state that is still going (and from reviewing: the clip may fail to save).
        case (.setup, .failure(let reason)):
            return finish(.failed(reason), effects: [])
        case (.checking, .failure(let reason)), (.calibrating, .failure(let reason)), (.armed, .failure(let reason)):
            return finish(.failed(reason), effects: [.stopSensors])
        case (.recording, .failure(let reason)):
            return finish(.failed(reason), effects: [.discardRecording, .stopSensors])
        case (.reviewing, .failure(let reason)):
            return finish(.failed(reason), effects: [.discardRecording])

        // The live picture ended.
        case (.checking, .sourceEnded), (.calibrating, .sourceEnded), (.armed, .sourceEnded):
            return finish(.failed(.cameraStopped), effects: [.stopSensors])
        case (.recording, .sourceEnded):
            return stopRecording(.sourceEnded)

        // The happy path.
        case (.setup, .begin):
            state = .checking
            return [.startSensors]
        case (.checking, .checksUpdated(isReady: true, _)):
            state = .calibrating
            return [.resetCalibration]
        case (.calibrating, .checksUpdated(isReady: false, _)):
            state = .checking
            return [.resetCalibration]
        case (.calibrating, .calibrationCompleted(let standing)):
            state = .armed
            calibration = standing
            countdownRemaining = configuration.armedCountdownSeconds
            return []
        case (.armed, .checksUpdated(_, isDeviceReady: false)):
            // The phone was disturbed: the calibration no longer describes this picture.
            state = .checking
            calibration = nil
            countdownRemaining = nil
            return [.resetCalibration]
        case (.armed, .tick(let seconds)):
            guard seconds.isFinite, seconds >= 0 else { return nil }
            let remaining = (countdownRemaining ?? 0) - seconds
            if remaining > Self.clockSlack {
                countdownRemaining = remaining
                return []
            }
            return startRecording()
        case (.armed, .startRequested):
            return startRecording()
        case (.recording, .tick(let seconds)):
            guard seconds.isFinite, seconds >= 0 else { return nil }
            recordingElapsed += seconds
            return autoStopIfDue() ?? []
        case (.recording, .passCompleted):
            guard configuration.environment == .outdoor else { return nil }
            passesCompleted += 1
            return passesCompleted >= configuration.outdoorPassTarget ? stopRecording(.passesCompleted) : []
        case (.recording, .stopRequested):
            return stopRecording(.manual)

        // Again.
        case (.reviewing, .retake), (.failed, .retake):
            self = CaptureFlow(configuration: configuration)
            state = .checking
            return [.startSensors]

        default:
            return nil
        }
    }

    private mutating func startRecording() -> [CaptureEffect] {
        state = .recording
        countdownRemaining = nil
        recordingElapsed = 0
        passesCompleted = 0
        return [.startRecording]
    }

    private mutating func stopRecording(_ reason: CaptureStopReason) -> [CaptureEffect] {
        state = .reviewing
        stopReason = reason
        return [.stopRecording(reason), .stopSensors]
    }

    /// Treadmill: the target duration. Outdoor: the time limit; with no pass filmed there is nothing to keep.
    private mutating func autoStopIfDue() -> [CaptureEffect]? {
        switch configuration.environment {
        case .treadmill:
            guard recordingElapsed + Self.clockSlack >= configuration.treadmillTargetDurationSeconds else { return nil }
            return stopRecording(.targetDurationReached)
        case .outdoor:
            guard recordingElapsed + Self.clockSlack >= configuration.outdoorTimeLimitSeconds else { return nil }
            if passesCompleted == 0 {
                return finish(.failed(.noPassRecorded), effects: [.discardRecording, .stopSensors])
            }
            return stopRecording(.timeLimitReached)
        }
    }

    private mutating func finish(_ end: CaptureFlowState, effects: [CaptureEffect]) -> [CaptureEffect] {
        state = end
        countdownRemaining = nil
        return effects
    }
}
