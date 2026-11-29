#if canImport(SwiftData)
import Core
import Foundation
import SwiftData

/// The three SwiftData stores of Formline, each with its own `ModelContainer`, its own schema and its own file:
///
/// - `main`: camera-derived results and things the runner typed in,
/// - `health`: the HealthKit-derived cache (device-only),
/// - `pain`: the pain journal (device-only).
///
/// Every configuration is created with `cloudKitDatabase: .none`: nothing here is ever attached to iCloud, whatever
/// entitlements the app has. Personal health information is not only unsynced, it is in different files from the
/// rest, and those files' folders are kept out of device backups (`StoreFileLayout.prepare()`).
public struct FormlineModelContainers: Sendable {
    /// Camera-derived results and things the runner typed in.
    public let main: ModelContainer
    /// The HealthKit-derived cache. Device-only.
    public let health: ModelContainer
    /// The pain journal. Device-only.
    public let pain: ModelContainer

    /// On-disk stores under `directory` (see `StoreFileLayout` for the folder layout).
    public static func onDisk(in directory: URL) throws -> FormlineModelContainers {
        let layout = StoreFileLayout(root: directory)
        try layout.prepare()
        return try FormlineModelContainers { database in
            ModelConfiguration(database.configurationName, schema: StoreSchema.schema(for: database),
                               url: layout.storeURL(for: database), allowsSave: true, cloudKitDatabase: .none)
        }
    }

    /// Stores that live only in memory, for tests and previews. `label` keeps the configurations of separate
    /// sets apart; use a different label per test.
    public static func inMemory(label: String = "default") throws -> FormlineModelContainers {
        try FormlineModelContainers { database in
            ModelConfiguration("\(database.configurationName)-\(label)", schema: StoreSchema.schema(for: database),
                               isStoredInMemoryOnly: true, allowsSave: true,
                               groupContainer: .none, cloudKitDatabase: .none)
        }
    }

    private init(configuration: (StoreDatabase) -> ModelConfiguration) throws {
        main = try Self.makeContainer(for: .main, configuration: configuration(.main))
        health = try Self.makeContainer(for: .health, configuration: configuration(.health))
        pain = try Self.makeContainer(for: .pain, configuration: configuration(.pain))
    }

    private static func makeContainer(for database: StoreDatabase, configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: StoreSchema.schema(for: database), migrationPlan: nil, configurations: [configuration])
    }

    /// The container that holds a store's entities.
    public func container(for database: StoreDatabase) -> ModelContainer {
        switch database {
        case .main: main
        case .health: health
        case .pain: pain
        }
    }

    /// The SwiftData-backed repositories, each bound to the one container that holds its entities.
    ///
    /// The model actors are created off the main actor on purpose: a model actor works on the queue of the
    /// context made in its initialiser, so creating one on the main actor would put its database work there.
    public func makeRepositories(flags: FeatureFlags = .defaults) async -> RepositorySet {
        let main = main
        let health = health
        let pain = pain
        return await Task.detached {
            RepositorySet(sessions: SwiftDataSessionRepository(modelContainer: main),
                          shoes: SwiftDataShoeRepository(modelContainer: main),
                          profile: SwiftDataProfileRepository(modelContainer: main),
                          drillProgress: SwiftDataDrillProgressRepository(modelContainer: main),
                          healthCache: SwiftDataHealthCacheRepository(modelContainer: health),
                          painJournal: SwiftDataPainJournalRepository(modelContainer: pain),
                          flags: flags)
        }.value
    }
}
#endif
