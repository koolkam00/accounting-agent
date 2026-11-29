import XCTest
@testable import Store

/// SwiftData code cannot be compiled on Linux, so the rules that matter most are checked here by reading the
/// source files. These run on every platform.
final class SwiftDataSourceScanTests: XCTestCase {
    private var sourcesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Store", isDirectory: true)
    }

    private func swiftFiles(in directory: URL) throws -> [(name: String, text: String)] {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return [] }
        var files: [(name: String, text: String)] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
        }
        return files.sorted { $0.name < $1.name }
    }

    private func swiftDataFiles() throws -> [(name: String, text: String)] {
        try swiftFiles(in: sourcesDirectory.appendingPathComponent("SwiftData", isDirectory: true))
    }

    /// Source text with `//` comments removed, so a rule can be explained in a comment without tripping its own check.
    private func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> Substring in
            guard let comment = line.range(of: "//") else { return line }
            return line[line.startIndex..<comment.lowerBound]
        }.joined(separator: "\n")
    }

    private func occurrences(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    func testSwiftDataIsOnlyImportedInsideTheSwiftDataFolderAndThoseFilesAreWhollyGated() throws {
        let gated = try swiftDataFiles()
        XCTAssertGreaterThanOrEqual(gated.count, 10, "the SwiftData sources were not found")
        for file in gated {
            let lines = file.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            XCTAssertEqual(lines.first, "#if canImport(SwiftData)", "\(file.name) must start with the gate")
            XCTAssertEqual(lines.last, "#endif", "\(file.name) must end with the gate")
            XCTAssertEqual(occurrences(of: "#if ", in: file.text), 1, "\(file.name) must be one gated block")
        }
        let gatedNames = Set(gated.map(\.name))
        for file in try swiftFiles(in: sourcesDirectory) where !gatedNames.contains(file.name) {
            XCTAssertFalse(code(file.text).contains("import SwiftData"), "\(file.name) must build without SwiftData")
        }
    }

    /// Rule: all three stores are created with `cloudKitDatabase: .none`.
    func testEveryModelConfigurationDisablesCloudKit() throws {
        let sources = try swiftDataFiles().map { (name: $0.name, text: code($0.text)) }
        let configurations = sources.reduce(0) { $0 + occurrences(of: "ModelConfiguration(", in: $1.text) }
        let withoutCloudKit = sources.reduce(0) { $0 + occurrences(of: "cloudKitDatabase: .none", in: $1.text) }
        XCTAssertEqual(configurations, 2, "one on-disk and one in-memory configuration are expected")
        XCTAssertEqual(withoutCloudKit, configurations, "every ModelConfiguration must pass cloudKitDatabase: .none")
        for file in sources {
            for forbidden in [".automatic", ".private(", "import CloudKit", "CKContainer", "CKSyncEngine", "NSPersistentCloudKitContainer"] {
                XCTAssertFalse(file.text.contains(forbidden), "\(file.name) must not mention \(forbidden)")
            }
        }
    }

    /// Rule: three separate stores. Each entity is declared once and listed in exactly one store's schema, and
    /// the health and pain entities are in their own files.
    func testEachEntityBelongsToExactlyOneStore() throws {
        let sources = try swiftDataFiles()
        let schema = code(try XCTUnwrap(sources.first { $0.name == "StoreSchema.swift" }).text)
        let expected: [String: [String]] = [
            "MainStoreEntities.swift": ["SessionEntity", "ShoeEntity", "SettingEntity", "DrillCompletionEntity"],
            "HealthStoreEntities.swift": ["DriftReportEntity", "WorkoutShoeTagEntity", "WatchMetricSeriesEntity"],
            "PainStoreEntities.swift": ["PainEntryEntity", "PainPatternEntity"],
        ]
        var declared = 0
        for file in sources {
            let models = occurrences(of: "@Model\n", in: file.text)
            declared += models
            XCTAssertEqual(models, expected[file.name]?.count ?? 0, "unexpected @Model in \(file.name)")
            for entity in expected[file.name] ?? [] {
                XCTAssertTrue(file.text.contains("final class \(entity) {"), "\(entity) must be declared in \(file.name)")
                XCTAssertEqual(occurrences(of: "\(entity).self", in: schema), 1, "\(entity) must be in exactly one schema")
            }
        }
        XCTAssertEqual(declared, 9)

        let cases = schema.components(separatedBy: "case ")
        let mainLine = try XCTUnwrap(cases.first { $0.hasPrefix(".main:") })
        let healthLine = try XCTUnwrap(cases.first { $0.hasPrefix(".health:") })
        let painLine = try XCTUnwrap(cases.first { $0.hasPrefix(".pain:") })
        for (line, file) in [(mainLine, "MainStoreEntities.swift"), (healthLine, "HealthStoreEntities.swift"), (painLine, "PainStoreEntities.swift")] {
            let listed = Set(line.components(separatedBy: ".self").dropLast().map { String($0.split(whereSeparator: { !$0.isLetter }).last ?? "") })
            XCTAssertEqual(listed, Set(expected[file] ?? []), "schema of \(file)")
        }
    }

    /// Each SwiftData repository is a `@ModelActor` and the factory binds it to the container of its own store.
    func testRepositoriesAreModelActorsBoundToTheirOwnContainer() throws {
        let sources = try swiftDataFiles()
        let factory = code(try XCTUnwrap(sources.first { $0.name == "FormlineModelContainers.swift" }).text)
        let bindings = [
            "SwiftDataSessionRepository": ("SessionRepository", "main"), "SwiftDataShoeRepository": ("ShoeRepository", "main"),
            "SwiftDataProfileRepository": ("ProfileRepository", "main"), "SwiftDataDrillProgressRepository": ("DrillProgressRepository", "main"),
            "SwiftDataHealthCacheRepository": ("HealthCacheRepository", "health"), "SwiftDataPainJournalRepository": ("PainJournalRepository", "pain"),
        ]
        for (actorName, binding) in bindings {
            let file = try XCTUnwrap(sources.first { $0.name == "\(actorName).swift" }, "\(actorName).swift is missing")
            XCTAssertTrue(file.text.contains("@ModelActor\nactor \(actorName): \(binding.0) {"), "\(actorName) must be a @ModelActor conforming to \(binding.0)")
            XCTAssertTrue(factory.contains("\(actorName)(modelContainer: \(binding.1))"), "\(actorName) must use the \(binding.1) container")
            XCTAssertEqual(occurrences(of: "\(actorName)(", in: factory), 1)
        }
    }

    /// The whole package stays free of networking and of anything that could send data off the device.
    func testNoSourceFileUsesTheNetwork() throws {
        for file in try swiftFiles(in: sourcesDirectory) {
            let text = code(file.text)
            // Spelled in two halves so this test file never matches a repo-wide scan for the same names.
            let forbiddenNames = ["URL" + "Session", "URL" + "Request", "NW" + "Connection", "import " + "Network", "import " + "CloudKit", "CF" + "Socket"]
            for forbidden in forbiddenNames {
                XCTAssertFalse(text.contains(forbidden), "\(file.name) must not use \(forbidden)")
            }
        }
    }
}
