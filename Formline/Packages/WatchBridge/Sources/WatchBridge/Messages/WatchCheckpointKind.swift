/// A moment the iPhone wants the runner to feel on the wrist, sent from the iPhone to the Watch.
///
/// The runner is usually several metres from the phone and cannot see its screen, so each step of a capture
/// is confirmed with a tap. The raw values are the wire tokens: add cases, never rename them.
public enum WatchCheckpointKind: String, Codable, Sendable, CaseIterable, Hashable {
    /// The standing calibration is done; the runner may move.
    case calibrationComplete
    /// The phone is armed and waiting for `start`.
    case armed
    /// Recording has begun.
    case recordingStarted
    /// Recording has ended and the clip was kept.
    case recordingStopped
    /// The capture was abandoned; nothing was kept.
    case captureCancelled
    /// The analysis has finished. The phone shows either a result or why it declined to give one.
    case analysisFinished
    /// A reminder during a run to think about the current cue.
    case formCheck

    /// The tap that goes with this checkpoint. Decided here so the Watch app plays it without deciding anything.
    public var haptic: WatchHapticStyle {
        switch self {
        case .calibrationComplete, .armed: .success
        case .recordingStarted: .start
        case .recordingStopped: .stop
        case .captureCancelled: .failure
        case .analysisFinished, .formCheck: .notification
        }
    }
}
