/// Where the iPhone's capture flow is, as the Watch remote needs to know it.
///
/// Every state of CaptureKit's capture flow has a phase here with the same token (CaptureKit's
/// `CaptureFlowState.name`), so the app translates one into the other with `WatchCapturePhase(rawValue:)` and
/// loses nothing. `inactive` is the one phase the capture flow does not have. This package may depend on Core
/// only, which is why the type is repeated here rather than shared; a test keeps the two lists in step.
/// The raw values are the wire tokens: add cases, never rename them.
public enum WatchCapturePhase: String, Codable, Sendable, CaseIterable, Hashable {
    /// The iPhone is not on the capture screen. Remote commands do nothing.
    case inactive
    /// Choosing the view and entering height or belt speed. The camera is not running yet.
    case setup
    /// The camera is live and the live checks are running; waiting for every blocking check to pass.
    case checking
    /// The runner is standing still for the standing calibration.
    case calibrating
    /// Ready and waiting for `start`.
    case armed
    /// Recording the clip.
    case recording
    /// The clip is recorded and is being looked at or analysed.
    case reviewing
    /// The runner backed out; no clip was kept.
    case cancelled
    /// The capture could not be completed; no clip was kept. The iPhone's screen says why.
    case failed
}
