/// Where the iPhone's capture flow is, as the Watch remote needs to know it.
///
/// The five capture phases are the states of CaptureKit's capture flow (setup → calibrating → armed →
/// recording → reviewing). This package may depend on Core only, so the app translates one into the other.
/// The raw values are the wire tokens: add cases, never rename them.
public enum WatchCapturePhase: String, Codable, Sendable, CaseIterable, Hashable {
    /// The iPhone is not on the capture screen. Remote commands do nothing.
    case inactive
    /// Framing the shot; the live checks are running.
    case setup
    /// The runner is standing still for the standing calibration.
    case calibrating
    /// Ready and waiting for `start`.
    case armed
    /// Recording the clip.
    case recording
    /// The clip is recorded and is being looked at or analysed.
    case reviewing
}
