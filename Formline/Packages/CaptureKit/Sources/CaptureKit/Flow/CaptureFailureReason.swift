import Foundation

/// Why a capture ended without a clip.
public enum CaptureFailureReason: String, Codable, Sendable, CaseIterable, Hashable {
    /// The device has no usable back camera, or no usable video format.
    case cameraUnavailable
    /// The runner has not allowed camera access.
    case cameraAccessDenied
    /// The live picture stopped before a clip was recorded (another app took the camera, a call came in).
    case cameraStopped
    /// The clip could not be written.
    case recorderFailed
    /// Outdoors: the time limit passed and the runner never crossed the picture.
    case noPassRecorded
    /// Recording stopped with nothing recorded.
    case nothingRecorded

    /// Plain words for the screen.
    public var message: String {
        switch self {
        case .cameraUnavailable: "This device has no camera Formline can film with."
        case .cameraAccessDenied: "Formline needs camera access to film your run. You can allow it in Settings."
        case .cameraStopped: "The camera stopped before the clip was finished."
        case .recorderFailed: "The clip could not be saved."
        case .noPassRecorded: "The camera did not see you run past."
        case .nothingRecorded: "Nothing was recorded."
        }
    }
}

/// Why a recording stopped and became a clip.
public enum CaptureStopReason: String, Codable, Sendable, CaseIterable, Hashable {
    /// Treadmill: the target duration was reached.
    case targetDurationReached
    /// Outdoor: the configured number of passes was filmed.
    case passesCompleted
    /// Outdoor: the time limit was reached with at least one pass filmed.
    case timeLimitReached
    /// The runner (or the Watch remote) asked to stop.
    case manual
    /// The live picture ended while recording; what was recorded is kept.
    case sourceEnded
}
