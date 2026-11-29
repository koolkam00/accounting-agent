/// The rule for one kind of record, before any flag is looked at.
///
/// A device-only rule has no input at all, so "never, under any flags" holds by construction: there is
/// nothing a flag could change.
public enum SyncRule: Sendable, Equatable, Hashable {
    /// Never leaves the device, whatever the flags say.
    case deviceOnly(SyncBlockReason)
    /// May sync only while flag `iCloudSessionSync` is on.
    case whenSessionSyncIsOn

    /// True for a rule no flag can change.
    public var isDeviceOnly: Bool {
        switch self {
        case .deviceOnly: true
        case .whenSessionSyncIsOn: false
        }
    }

    /// The policy this rule gives. `sessionSyncIsOn` is the value of flag `iCloudSessionSync`, the only input.
    public func policy(sessionSyncIsOn: Bool) -> SyncPolicy {
        switch self {
        case .deviceOnly(let reason): .never(reason)
        case .whenSessionSyncIsOn: sessionSyncIsOn ? .allowed : .never(.iCloudSessionSyncOff)
        }
    }
}
