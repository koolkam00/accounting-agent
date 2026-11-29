/// Something that can move allowed records between the runner's devices.
///
/// The MVP has exactly one implementation, `DisabledSyncEngine`, which moves nothing. A real engine
/// arrives in v1.1 behind flag `iCloudSessionSync`.
public protocol SyncEngineProviding: Sendable {
    /// What the engine is doing right now.
    func status() async -> SyncEngineStatus

    /// Hands the engine the records of a plan to send later. An engine takes a `SyncPlan`, never a bare list,
    /// so every record it sees has passed `SyncMapping`.
    /// - Returns: the records the engine took on. A disabled engine takes none.
    @discardableResult
    func submit(_ plan: SyncPlan) async -> [SyncRecordReference]

    /// Sends what was taken on and fetches what the runner's other devices sent.
    /// - Returns: the status afterwards.
    @discardableResult
    func synchronize() async -> SyncEngineStatus
}
