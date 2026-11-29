/// The result of checking a list of changed records against `SyncMapping`.
///
/// Only `SyncPlanner` can make a plan (the initializer is not public), and a sync engine takes a plan rather
/// than a bare list of records. So nothing reaches an engine without having passed the mapping.
public struct SyncPlan: Sendable, Equatable {
    /// Records the mapping allows, in the order they were given.
    public let recordsToSend: [SyncRecordReference]
    /// Records that stay on the device, each with its reason, in the order they were given.
    public let withheld: [WithheldRecord]

    init(recordsToSend: [SyncRecordReference], withheld: [WithheldRecord]) {
        self.recordsToSend = recordsToSend
        self.withheld = withheld
    }

    /// True when the plan sends nothing. Always true with default flags.
    public var sendsNothing: Bool { recordsToSend.isEmpty }
}
