import Foundation

/// Where a guided capture is.
///
/// ```
/// setup → checking ⇄ calibrating → armed → recording → reviewing
///            ↑__________________________|                 (armed falls back when the phone is disturbed)
/// any state → cancelled        any active state → failed(reason)
/// ```
public enum CaptureFlowState: Sendable, Equatable, Hashable {
    /// Choosing view and environment, entering height and belt speed. The camera is not running.
    case setup
    /// The camera is live and the gates are being checked. Waiting for every blocking check to pass.
    case checking
    /// The runner stands still in the picture for the standing calibration (about a second).
    case calibrating
    /// Calibrated. Counting down to the recording (or waiting for a manual start).
    case armed
    /// Recording the clip.
    case recording
    /// The clip is recorded.
    case reviewing
    /// The runner left without a clip.
    case cancelled
    /// The capture could not be completed.
    case failed(CaptureFailureReason)

    /// Stable token for logs and for mapping to the Watch's capture phases.
    public var name: String {
        switch self {
        case .setup: "setup"
        case .checking: "checking"
        case .calibrating: "calibrating"
        case .armed: "armed"
        case .recording: "recording"
        case .reviewing: "reviewing"
        case .cancelled: "cancelled"
        case .failed: "failed"
        }
    }

    /// True for the states in which the camera and the motion sensor are running.
    public var usesSensors: Bool {
        switch self {
        case .checking, .calibrating, .armed, .recording: true
        case .setup, .reviewing, .cancelled, .failed: false
        }
    }

    /// True once the capture is over one way or the other: a clip, a cancellation or a failure.
    public var isFinished: Bool {
        switch self {
        case .reviewing, .cancelled, .failed: true
        case .setup, .checking, .calibrating, .armed, .recording: false
        }
    }

    /// One representative of every state, for tables and tests.
    public static let allStates: [CaptureFlowState] =
        [.setup, .checking, .calibrating, .armed, .recording, .reviewing, .cancelled] + CaptureFailureReason.allCases.map(CaptureFlowState.failed)
}
