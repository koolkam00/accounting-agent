import Core

/// Keeps the Watch link behind its feature flag.
///
/// The Watch app is v1.1, behind flag `watchCompanion`, which is off by default. The composition root asks
/// here for its transport, so a build with the flag off cannot end up with a live link by oversight.
public enum WatchTransportGate {
    /// True when flag `watchCompanion` is on.
    public static func isLinkAllowed(flags: FeatureFlags) -> Bool {
        flags.isEnabled(.watchCompanion)
    }

    /// The transport to use: `candidate` when flag `watchCompanion` is on, otherwise `UnavailableWatchTransport`.
    /// `candidate` is not even created while the flag is off.
    public static func transport(flags: FeatureFlags, whenAllowed candidate: @autoclosure () -> any WatchTransport) -> any WatchTransport {
        isLinkAllowed(flags: flags) ? candidate() : UnavailableWatchTransport()
    }
}
