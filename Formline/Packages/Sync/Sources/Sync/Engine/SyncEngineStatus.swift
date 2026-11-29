/// What a sync engine is doing.
///
/// The MVP only ever reports `.disabled`. The other values are reserved for the v1.1 engine.
public enum SyncEngineStatus: String, Codable, Sendable, CaseIterable {
    /// Nothing is sent and nothing is fetched.
    case disabled
    /// [v1.1] On, with nothing waiting.
    case idle
    /// [v1.1] Sending or fetching.
    case syncing
    /// [v1.1] On, but unable to run right now, for example because no iCloud account is signed in.
    case unavailable
}
