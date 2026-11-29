/// The kind of tap the Watch plays for a checkpoint.
///
/// Each case is named after the watchOS haptic of the same name, so the Watch app maps one to the other with
/// no decisions of its own. A tap is never the only signal: the Watch also shows the checkpoint as text.
public enum WatchHapticStyle: String, Sendable, CaseIterable, Hashable {
    /// Something needs a look.
    case notification
    /// An activity began.
    case start
    /// An activity ended.
    case stop
    /// A step finished as intended.
    case success
    /// A step did not finish.
    case failure
}
