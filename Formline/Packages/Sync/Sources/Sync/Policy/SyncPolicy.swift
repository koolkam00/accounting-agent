/// Whether one kind of record may be sent to the runner's private iCloud database, under one set of flags.
///
/// Ask `SyncMapping.policy(for:flags:)`; do not build a policy by hand to decide what to send.
public enum SyncPolicy: Sendable, Equatable, Hashable {
    /// The record stays on the device, for the reason given.
    case never(SyncBlockReason)
    /// The record may be synced.
    case allowed

    /// True only for `.allowed`.
    public var isAllowed: Bool {
        switch self {
        case .allowed: true
        case .never: false
        }
    }

    /// Why the record stays on the device; `nil` when it may sync.
    public var blockReason: SyncBlockReason? {
        switch self {
        case .never(let reason): reason
        case .allowed: nil
        }
    }
}
