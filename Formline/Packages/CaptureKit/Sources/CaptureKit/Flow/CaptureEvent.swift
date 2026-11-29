import Core
import Foundation

/// Everything that can happen to a capture. Events that make no sense in the current state are ignored.
public enum CaptureEvent: Sendable, Equatable {
    /// The runner finished setting up; start the camera and the checks. (`setup`)
    case begin
    /// A new evaluation of the live gates. `isReady` is the debounced verdict over all blocking checks;
    /// `isDeviceReady` covers only the setup and device checks. (`checking`, `calibrating`, `armed`)
    case checksUpdated(isReady: Bool, isDeviceReady: Bool)
    /// The standing calibration is done. (`calibrating`)
    case calibrationCompleted(StandingCalibration)
    /// Start recording now instead of waiting for the countdown. (`armed`)
    case startRequested
    /// Time passed on the capture clock, in seconds since the previous tick. Drives the countdown while armed
    /// and the recording clock. (`armed`, `recording`)
    case tick(TimeInterval)
    /// Outdoors: the runner crossed the picture and left it. (`recording`)
    case passCompleted
    /// Stop recording now and keep the clip. (`recording`)
    case stopRequested
    /// The live picture ended.
    case sourceEnded
    /// Something broke.
    case failure(CaptureFailureReason)
    /// The runner backed out.
    case cancel
    /// Film again after a clip or a failure. (`reviewing`, `failed`)
    case retake
}

/// What the owner of the flow must do after a transition. Nothing here ever asks for money or shows a store.
public enum CaptureEffect: Sendable, Equatable, Hashable {
    /// Start the camera's live picture and the motion sensor.
    case startSensors
    /// Stop them.
    case stopSensors
    /// Throw away any standing-calibration progress and start collecting afresh.
    case resetCalibration
    /// Start writing the clip.
    case startRecording
    /// Finish writing the clip; it is kept.
    case stopRecording(CaptureStopReason)
    /// Stop writing and delete what was written.
    case discardRecording
}
