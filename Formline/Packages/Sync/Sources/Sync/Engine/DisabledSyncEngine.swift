/// The MVP default: an engine that sends nothing, fetches nothing and keeps nothing.
///
/// It has no stored state and takes no flags, so no flag can make it do anything.
public struct DisabledSyncEngine: SyncEngineProviding {
    /// Makes the engine. There is nothing to configure.
    public init() {}

    /// Always `.disabled`.
    public func status() async -> SyncEngineStatus { .disabled }

    /// Takes on nothing, whatever the plan allows.
    @discardableResult
    public func submit(_ plan: SyncPlan) async -> [SyncRecordReference] { [] }

    /// Does nothing and stays `.disabled`.
    @discardableResult
    public func synchronize() async -> SyncEngineStatus { .disabled }
}
