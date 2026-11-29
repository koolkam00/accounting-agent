import Core
import XCTest
@testable import Store

final class StoreFileLayoutTests: XCTestCase {
    /// The three SwiftData stores are three different files in three different folders.
    func testEveryStoreHasItsOwnFileAndFolder() {
        let layout = StoreFileLayout(root: URL(fileURLWithPath: "/tmp/formline-layout", isDirectory: true))
        let storeURLs = StoreDatabase.allCases.map { layout.storeURL(for: $0) }
        XCTAssertEqual(Set(storeURLs.map(\.path)).count, 3)
        XCTAssertEqual(Set(storeURLs.map { $0.deletingLastPathComponent().path }).count, 3)
        XCTAssertEqual(Set(StoreDatabase.allCases.map(\.storeFileName)).count, 3)
        XCTAssertEqual(Set(StoreDatabase.allCases.map(\.configurationName)).count, 3)
        XCTAssertEqual(layout.storeURL(for: .main).path, "/tmp/formline-layout/Main/Formline.store")
        XCTAssertEqual(layout.storeURL(for: .health).path, "/tmp/formline-layout/Health/FormlineHealth.store")
        XCTAssertEqual(layout.storeURL(for: .pain).path, "/tmp/formline-layout/Pain/FormlinePain.store")
        XCTAssertEqual(layout.mediaRoot.path, "/tmp/formline-layout/Media")

        let folders = StorageLocation.allCases.map { layout.directory(for: $0).path }
        XCTAssertEqual(Set(folders).count, StorageLocation.allCases.count)
    }

    func testDatabasesAndLocationsMapOntoEachOther() {
        for database in StoreDatabase.allCases {
            XCTAssertEqual(database.location.database, database)
        }
        XCTAssertNil(StorageLocation.mediaFiles.database)
        XCTAssertEqual(StorageLocation.allCases.compactMap(\.database), StoreDatabase.allCases)
    }

    /// Privacy default: everything except the main store stays out of device backups.
    func testPersonalHealthStoresAndMediaAreExcludedFromBackup() {
        XCTAssertFalse(StorageLocation.mainStore.isExcludedFromBackup)
        XCTAssertTrue(StorageLocation.healthStore.isExcludedFromBackup)
        XCTAssertTrue(StorageLocation.painStore.isExcludedFromBackup)
        XCTAssertTrue(StorageLocation.mediaFiles.isExcludedFromBackup)
        for location in StorageLocation.allCases where location.holdsPersonalHealthInformation {
            XCTAssertTrue(location.isExcludedFromBackup, "\(location) holds personal health information")
        }
    }

    func testPrepareCreatesTheFoldersAndRemoveEverythingDeletesThem() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let layout = StoreFileLayout(root: temp.url.appendingPathComponent("Stores", isDirectory: true))

        try layout.prepare()
        try layout.prepare()
        for location in StorageLocation.allCases {
            var isDirectory: ObjCBool = false
            XCTAssertTrue(FileManager.default.fileExists(atPath: layout.directory(for: location).path, isDirectory: &isDirectory))
            XCTAssertTrue(isDirectory.boolValue)
        }

        try Data("x".utf8).write(to: layout.storeURL(for: .pain))
        try layout.removeEverything()
        XCTAssertFalse(FileManager.default.fileExists(atPath: layout.root.path))
        try layout.removeEverything()
    }
}
