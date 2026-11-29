import Core
import Foundation
import XCTest

/// Text scans of this package's own files.
///
/// Spec §2.3: the MVP ships "No sync". So until the v1.1 pass adds an engine, nothing in Sources may import
/// the iCloud framework or anything else that could move data off the device, and the mapping's switch may
/// not grow a catch-all clause.
///
/// Every symbol below is spelled in pieces, so that this file passes its own scan (and any repo-wide one).
enum SyncSourceScan {
    private static func joined(_ pieces: [[String]]) -> [String] {
        pieces.map { $0.joined() }
    }

    /// The iCloud framework, its types, and the other iCloud storage routes.
    static let cloudSymbols = joined([
        ["Cloud", "Kit"], ["CK", "SyncEngine"], ["CK", "Container"], ["CK", "Database"], ["CK", "Record"],
        ["CK", "Share"], ["CK", "Asset"], ["CK", "Error"], ["NSPersistent", "Cloud"], ["Ubi", "quit"],
    ])

    /// Other ways off the device.
    static let networkSymbols = joined([
        ["URL", "Session"], ["URL", "Request"], ["NW", "Connection"], ["NW", "Listener"], ["import ", "Network"],
        ["CF", "Network"], ["Web", "Socket"], ["Web", "Kit"], ["Multipeer", "Connectivity"], ["Watch", "Connectivity"],
        ["WC", "Session"], ["ht", "tp"], ["socket", "("],
    ])

    static var all: [String] { cloudSymbols + networkSymbols }

    /// Symbols found in `text`, ignoring case.
    static func hits(in text: String, symbols: [String] = all) -> [String] {
        symbols.filter { text.range(of: $0, options: .caseInsensitive) != nil }
    }

    /// Module names of every `import` statement: `@testable import X`, `import struct X.Y`, an import with an
    /// access level in front (`internal import X`, `public import X`, which Swift 6 allows), and a second
    /// import after a `;` on the same line.
    static func importedModules(in text: String) -> [String] {
        let pattern = #/(?:^|;)\s*(?:(?:@[A-Za-z_]+(?:\([^)]*\))?|public|package|internal|fileprivate|private)\s+)*import\s+(?:(?:class|struct|enum|protocol|func|var|let|typealias)\s+)?([A-Za-z_][A-Za-z0-9_]*)/#
        return text.components(separatedBy: "\n").flatMap { line in
            // A trailing `//` comment is not code: cut it off before looking for a second statement.
            let code = line.range(of: "//").map { line[..<$0.lowerBound] } ?? line[...]
            return code.matches(of: pattern).map { String($0.1) }
        }
    }

    /// Catch-all clauses of a `switch`: `default:`, the `@unknown` one for enums from other modules, and a
    /// `case` clause holding a pattern that matches anything (`case _`, `case let name`, `case var name`),
    /// first or later in its list and however it is spaced. Looks at lines that begin with `case`, and at
    /// lines that begin with `_` (a wildcard on a continuation line of a long list), so an `if case let` or
    /// a `guard let a, let b` is not mistaken for one.
    static func catchAllClauses(in code: String) -> [String] {
        let defaults = code.matches(of: #/(?:@unknown\s+)?\bdefault\s*:/#).map { String($0.0) }
        let matchesAnything = #/(?:^\s*(?:case\s+)?|,\s*)(?:(?:let|var)\s+[A-Za-z_][A-Za-z0-9_]*|_|\(\s*_\s*\))\s*(?::|,|where\b)/#
        let caseLines = code.components(separatedBy: "\n").filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("case") || trimmed.hasPrefix("_")
        }
        return defaults + caseLines.flatMap { line in line.matches(of: matchesAnything).map { String($0.0) } }
    }

    /// Enum cases named in `code` as `.name`.
    static func namedCases(in code: String) -> Set<String> {
        Set(code.matches(of: #/\.([a-z][A-Za-z0-9]*)\b/#).map { String($0.1) })
    }
}

final class SyncSourceScanTests: XCTestCase {
    private static let expectedSources = [
        "Sources/Sync/Engine/DisabledSyncEngine.swift",
        "Sources/Sync/Engine/SyncEngineProviding.swift",
        "Sources/Sync/Engine/SyncEngineStatus.swift",
        "Sources/Sync/Planning/SyncPlan.swift",
        "Sources/Sync/Planning/SyncPlanner.swift",
        "Sources/Sync/Planning/SyncRecordReference.swift",
        "Sources/Sync/Planning/WithheldRecord.swift",
        "Sources/Sync/Policy/SyncBlockReason+Explanation.swift",
        "Sources/Sync/Policy/SyncBlockReason.swift",
        "Sources/Sync/Policy/SyncMapping.swift",
        "Sources/Sync/Policy/SyncPolicy.swift",
        "Sources/Sync/Policy/SyncRule.swift",
    ]

    // MARK: The MVP ships no sync

    /// Spec §2.3 [MVP]: "No sync." Until the v1.1 pass, this list is the whole package: adding a file (an engine,
    /// say) fails here first, so it cannot arrive unnoticed.
    func testTheSourcesAreExactlyTheFilesThisTestKnows() throws {
        let sources = try PackageFiles.swiftFiles(under: "Sources")
        XCTAssertEqual(sources.map(\.path), Self.expectedSources)
        for file in sources {
            XCTAssertFalse(file.contents.isEmpty, file.path)
        }
    }

    func testNoSourceFileMentionsTheICloudFrameworkOrAnyOtherWayOffTheDevice() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            // Whole file, comments included.
            XCTAssertEqual(SyncSourceScan.hits(in: file.contents, symbols: SyncSourceScan.cloudSymbols), [], file.path)
            XCTAssertEqual(SyncSourceScan.hits(in: file.contents, symbols: SyncSourceScan.networkSymbols), [], file.path)
        }
    }

    /// Contract B2: Sync may depend on Core only. An import allow-list also rules out every Apple framework
    /// that could store or send anything, however the import is written.
    func testSourcesImportOnlyCoreAndFoundation() throws {
        var seen = Set<String>()
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            let modules = SyncSourceScan.importedModules(in: file.contents)
            XCTAssertTrue(Set(modules).isSubset(of: ["Core", "Foundation"]), "\(file.path) imports \(modules)")
            seen.formUnion(modules)
        }
        XCTAssertEqual(seen, ["Core", "Foundation"], "the scan read the import lines")
    }

    func testNoSourceFileIsCompiledForOnePlatformOnly() throws {
        // No `#if os(iOS)` adapter exists yet: everything in this package is compiled and tested on Linux.
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertNil(file.code.range(of: "#if"), "\(file.path) has a conditional block")
            XCTAssertNil(file.code.range(of: "canImport"), file.path)
        }
    }

    // MARK: The mapping's switch

    /// "an exhaustive switch (no default clause, so adding a RecordKind forces a decision)".
    func testNoSwitchInThePackageHasACatchAllClause() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertEqual(SyncSourceScan.catchAllClauses(in: file.code), [], "\(file.path) has a catch-all clause")
        }
        let mapping = try PackageFiles.file("Sources/Sync/Policy/SyncMapping.swift")
        XCTAssertNotNil(mapping.code.range(of: "switch kind {"), "the mapping decides with a switch over the kind")
    }

    /// Every RecordKind case is covered, by name: the compiler checks the switch is exhaustive, and this checks
    /// that no case is reached through a pattern that would also swallow a future one.
    func testTheMappingNamesEveryRecordKindCase() throws {
        let mapping = try PackageFiles.file("Sources/Sync/Policy/SyncMapping.swift")
        let named = SyncSourceScan.namedCases(in: mapping.code)
        for kind in RecordKind.allCases {
            XCTAssertTrue(named.contains(kind.rawValue), "SyncMapping does not name .\(kind.rawValue)")
        }
        XCTAssertNil(mapping.code.range(of: "case _"), "a wildcard pattern would swallow a future kind")
        XCTAssertNil(mapping.code.range(of: "case let "), "a binding pattern would swallow a future kind")
    }

    // MARK: Manifest and house rules

    /// Contract B2 and A.11: local path dependencies only, and only Core.
    func testManifestDependsOnlyOnTheLocalCorePackage() throws {
        let manifest = try PackageFiles.manifest().contents
        let packages = manifest.matches(of: #/\.package\(([^)]*)\)/#).map { String($0.1) }
        XCTAssertEqual(packages, [#"path: "../Core""#])
        XCTAssertNil(manifest.range(of: "url:"))
        let products = Set(manifest.matches(of: #/\.product\(name: "([A-Za-z]+)", package: "([A-Za-z]+)"\)/#).map { "\($0.1)/\($0.2)" })
        XCTAssertEqual(products, ["Core/Core"])
        XCTAssertNotNil(manifest.range(of: "// swift-tools-version: 6.0"))
        XCTAssertNotNil(manifest.range(of: "swiftLanguageModes: [.v6]"))
        XCTAssertNotNil(manifest.range(of: "platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)]"))
        XCTAssertEqual(SyncSourceScan.hits(in: manifest), [])
    }

    /// Contract A.5: no global mutable state and no escape hatches. Contract A.9: no type named after the module.
    func testSourcesUseNoEscapeHatchesOrCrashingShortcuts() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            let code = file.code
            for banned in ["nonisolated(unsafe)", "@unchecked", "try!", "fatalError(", "preconditionFailure(", "as!", "@preconcurrency",
                           "static var shared", "static let shared", "UserDefaults", "FileManager"] {
                XCTAssertNil(code.range(of: banned), "\(file.path) uses \(banned)")
            }
            XCTAssertEqual(code.matches(of: #/\bstatic\s+var\s+\w+\s*(?::[^={]+)?=/#).map { String($0.0) }, [], "\(file.path) has a stored static var")
            XCTAssertEqual(code.matches(of: #/\b(?:struct|class|enum|actor|protocol|typealias)\s+Sync\b/#).map { String($0.0) }, [],
                           "\(file.path) declares a type named after the module")
        }
    }

    /// Contract A.8 and A.11: the tests reach for nothing off the device either.
    func testTestsAreFreeOfTheSameSymbolsAndImportOnlyWhatTheyMay() throws {
        let tests = try PackageFiles.swiftFiles(under: "Tests")
        XCTAssertTrue(tests.contains { $0.path == "Tests/SyncTests/SyncSourceScanTests.swift" }, "this file was not scanned")
        XCTAssertGreaterThanOrEqual(tests.count, 8)
        for file in tests {
            XCTAssertEqual(SyncSourceScan.hits(in: file.contents), [], file.path)
            let modules = Set(SyncSourceScan.importedModules(in: file.contents))
            XCTAssertTrue(modules.isSubset(of: ["Sync", "Core", "Foundation", "XCTest"]), "\(file.path) imports \(modules)")
        }
    }

    // MARK: The scanner itself is checked

    func testTheScannerFindsWhatItLooksFor() {
        for symbol in SyncSourceScan.all {
            XCTAssertEqual(SyncSourceScan.hits(in: "let x = 1\n    // \(symbol.uppercased()) hidden in a comment\n", symbols: [symbol]), [symbol], symbol)
            XCTAssertEqual(SyncSourceScan.hits(in: "prefix" + symbol + "suffix", symbols: [symbol]), [symbol])
        }
        XCTAssertEqual(SyncSourceScan.hits(in: "import Core\nimport Foundation\npublic enum SyncPolicy { case allowed }\n"), [])

        let framework = "Cloud" + "Kit"
        let imports = [
            "import Core",
            "@testable import Sync",
            "@preconcurrency import " + framework,
            "  import class " + framework + ".Something",
            "// import Commented",
            "let important = 1",
        ].joined(separator: "\n")
        XCTAssertEqual(SyncSourceScan.importedModules(in: imports), ["Core", "Sync", framework, framework])

        let switches = """
        switch kind {
        case .session: true
        default: false
        }
        switch other {
        case .a: 1
        @unknown default: 2
        }
        let defaults = FeatureFlags.defaults
        func f(value: Int = 0) {}
        """
        XCTAssertEqual(SyncSourceScan.catchAllClauses(in: switches).count, 2)
        XCTAssertEqual(SyncSourceScan.catchAllClauses(in: "let flags: FeatureFlags = .defaults\ncase .a, .b: x\n"), [])

        XCTAssertEqual(SyncSourceScan.namedCases(in: "case .session, .sessionVideo:\n    .deviceOnly(.painJournal)"),
                       ["session", "sessionVideo", "deviceOnly", "painJournal"])
        XCTAssertFalse(SyncSourceScan.namedCases(in: "case .sessionVideo:").contains("session"), "a longer name does not count as a shorter one")
    }

    func testCommentsAreLeftOutOfTheCodeView() {
        let file = PackageFiles.File(path: "x.swift", contents: "// default: in a comment\nlet a = 1 // default: trailing\n    /// default: doc\nlet b = 2\n")
        XCTAssertEqual(file.codeLines, ["let a = 1 ", "let b = 2", ""])
        XCTAssertEqual(SyncSourceScan.catchAllClauses(in: file.code), [])
    }
}
