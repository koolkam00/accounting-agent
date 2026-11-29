#if canImport(SwiftData)
import Core
import SwiftData
import XCTest
@testable import Store

/// Rule: THREE separate stores (main, health, pain), each its own `ModelContainer` and file, none with a
/// CloudKit database.
final class FormlineModelContainersTests: XCTestCase {
    private func soleConfiguration(of container: ModelContainer, file: StaticString = #filePath, line: UInt = #line) throws -> ModelConfiguration {
        XCTAssertEqual(container.configurations.count, 1, "each store has exactly one configuration", file: file, line: line)
        return try XCTUnwrap(container.configurations.first, file: file, line: line)
    }

    func testOnDiskContainersUseThreeDistinctFilesAndConfigurations() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let containers = try FormlineModelContainers.onDisk(in: temp.url.appendingPathComponent("Stores", isDirectory: true))

        var urls: [URL] = []
        var names: [String] = []
        for database in StoreDatabase.allCases {
            let configuration = try soleConfiguration(of: containers.container(for: database))
            XCTAssertFalse(configuration.isStoredInMemoryOnly)
            XCTAssertEqual(configuration.name, database.configurationName)
            XCTAssertEqual(configuration.url.lastPathComponent, database.storeFileName)
            XCTAssertEqual(configuration.url.deletingLastPathComponent().lastPathComponent, database.location.directoryName)
            urls.append(configuration.url)
            names.append(configuration.name)
        }
        XCTAssertEqual(Set(urls.map(\.path)).count, 3, "three different store files")
        XCTAssertEqual(Set(urls.map { $0.deletingLastPathComponent().path }).count, 3, "in three different folders")
        XCTAssertEqual(Set(names).count, 3)
        XCTAssertFalse(containers.main === containers.health)
        XCTAssertFalse(containers.main === containers.pain)
        XCTAssertFalse(containers.health === containers.pain)
    }

    func testNoContainerHasACloudKitDatabase() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let onDisk = try FormlineModelContainers.onDisk(in: temp.url.appendingPathComponent("Stores", isDirectory: true))
        let inMemory = try FormlineModelContainers.inMemory(label: "no-cloudkit")
        for containers in [onDisk, inMemory] {
            for database in StoreDatabase.allCases {
                let configuration = try soleConfiguration(of: containers.container(for: database))
                XCTAssertNil(configuration.cloudKitContainerIdentifier, "\(database) must not have a CloudKit container")
            }
        }
    }

    func testInMemoryContainersAreSeparateAndKeepNothingOnDisk() throws {
        let containers = try FormlineModelContainers.inMemory(label: "in-memory")
        var names: [String] = []
        for database in StoreDatabase.allCases {
            let configuration = try soleConfiguration(of: containers.container(for: database))
            XCTAssertTrue(configuration.isStoredInMemoryOnly)
            names.append(configuration.name)
        }
        XCTAssertEqual(Set(names).count, 3)
        XCTAssertFalse(containers.main === containers.health)
        XCTAssertFalse(containers.health === containers.pain)
    }

    /// Each store's schema holds only its own entities, so a health or pain record cannot be saved into the main
    /// store (or the other way round).
    func testEachStoreSchemaHoldsOnlyItsOwnEntities() throws {
        let containers = try FormlineModelContainers.inMemory(label: "schemas")
        let main = Set(containers.main.schema.entities.map(\.name))
        let health = Set(containers.health.schema.entities.map(\.name))
        let pain = Set(containers.pain.schema.entities.map(\.name))

        XCTAssertEqual(main, ["SessionEntity", "ShoeEntity", "SettingEntity", "DrillCompletionEntity"])
        XCTAssertEqual(health, ["DriftReportEntity", "WorkoutShoeTagEntity", "WatchMetricSeriesEntity"])
        XCTAssertEqual(pain, ["PainEntryEntity", "PainPatternEntity"])
        XCTAssertTrue(main.isDisjoint(with: health))
        XCTAssertTrue(main.isDisjoint(with: pain))
        XCTAssertTrue(health.isDisjoint(with: pain))
        for database in StoreDatabase.allCases {
            XCTAssertEqual(containers.container(for: database).schema.entities.count, StoreSchema.models(for: database).count)
        }
    }

    /// Two sets with different labels do not share data.
    func testSeparateInMemorySetsDoNotShareData() async throws {
        let first = try await FormlineModelContainers.inMemory(label: "isolated-a").makeRepositories()
        let second = try await FormlineModelContainers.inMemory(label: "isolated-b").makeRepositories()
        try await first.sessions.save(Sample.session(1))
        let inFirst = try await first.sessions.allSessions()
        XCTAssertEqual(inFirst.count, 1)
        let inSecond = try await second.sessions.allSessions()
        XCTAssertTrue(inSecond.isEmpty)
    }

    #if os(iOS)
    /// Privacy default: the folders of the health and pain stores and the media folder are kept out of device
    /// backups; the main store is not.
    func testPersonalHealthStoreFoldersAreExcludedFromBackup() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let directory = temp.url.appendingPathComponent("Stores", isDirectory: true)
        _ = try FormlineModelContainers.onDisk(in: directory)
        let layout = StoreFileLayout(root: directory)
        for location in StorageLocation.allCases {
            let values = try layout.directory(for: location).resourceValues(forKeys: [.isExcludedFromBackupKey])
            XCTAssertEqual(values.isExcludedFromBackup ?? false, location.isExcludedFromBackup, "\(location)")
        }
    }
    #endif
}
#endif
