import Core
import Foundation

/// The six repositories the app works with, wired once at the composition root.
/// `inMemory` is what Linux tests, previews and UI tests use; on device `FormlineModelContainers` builds the
/// SwiftData-backed set.
public struct RepositorySet: Sendable {
    public let sessions: any SessionRepository
    public let shoes: any ShoeRepository
    public let profile: any ProfileRepository
    public let drillProgress: any DrillProgressRepository
    public let healthCache: any HealthCacheRepository
    public let painJournal: any PainJournalRepository

    /// The pain journal is always wrapped in `FlagGatedPainJournalRepository`, so it only accepts writes while
    /// its flag is on.
    public init(sessions: any SessionRepository, shoes: any ShoeRepository, profile: any ProfileRepository,
                drillProgress: any DrillProgressRepository, healthCache: any HealthCacheRepository,
                painJournal: any PainJournalRepository, flags: FeatureFlags) {
        self.sessions = sessions
        self.shoes = shoes
        self.profile = profile
        self.drillProgress = drillProgress
        self.healthCache = healthCache
        self.painJournal = FlagGatedPainJournalRepository(painJournal, flags: flags)
    }

    /// Empty repositories that live only as long as the process.
    public static func inMemory(flags: FeatureFlags = .defaults) -> RepositorySet {
        RepositorySet(sessions: InMemorySessionRepository(), shoes: InMemoryShoeRepository(),
                      profile: InMemoryProfileRepository(), drillProgress: InMemoryDrillProgressRepository(),
                      healthCache: InMemoryHealthCacheRepository(), painJournal: InMemoryPainJournalRepository(),
                      flags: flags)
    }

    /// Every repository, most sensitive first (the order `DataEraser` deletes in).
    public var holders: [any RecordHolding] {
        [painJournal, healthCache, sessions, drillProgress, shoes, profile]
    }
}
