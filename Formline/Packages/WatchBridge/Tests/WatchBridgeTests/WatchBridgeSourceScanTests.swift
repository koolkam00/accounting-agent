import Core
import Foundation
import XCTest

/// Text scans of this package's own files.
///
/// The MVP has the message vocabulary and the transports that need no Watch framework, and no code against
/// Apple's Watch link yet. So nothing in Sources may name Apple's Watch frameworks, or anything else that
/// could move data off the device.
///
/// Every symbol below is spelled in pieces, so that this file passes its own scan (and any repo-wide one).
enum WatchBridgeSourceScan {
    private static func joined(_ pieces: [[String]]) -> [String] {
        pieces.map { $0.joined() }
    }

    /// Apple's Watch link and Watch UI frameworks and their types.
    static let watchFrameworkSymbols = joined([
        ["Watch", "Connectivity"], ["WC", "Session"], ["Watch", "Kit"], ["WK", "Interface"], ["WK", "Haptic"],
        ["WK", "Application"], ["WK", "Extension"],
    ])

    /// Other ways off the device.
    static let networkSymbols = joined([
        ["URL", "Session"], ["URL", "Request"], ["NW", "Connection"], ["NW", "Listener"], ["import ", "Network"],
        ["CF", "Network"], ["Web", "Socket"], ["Web", "Kit"], ["Multipeer", "Connectivity"], ["Cloud", "Kit"],
        ["ht", "tp"], ["socket", "("],
    ])

    /// Hard constraints of spec §1 that have no business in this package at all.
    static let forbiddenTopics = joined([
        ["pro", "nation"], ["rear", "foot"], ["micro", "phone"], ["AV", "AudioSession"], ["HK", "HealthStore"],
        ["Health", "Kit"], ["Ad", "Support"], ["AppTracking", "Transparency"],
    ])

    static var all: [String] { watchFrameworkSymbols + networkSymbols + forbiddenTopics }

    /// Symbols found in `text`, ignoring case.
    static func hits(in text: String, symbols: [String] = all) -> [String] {
        symbols.filter { text.range(of: $0, options: .caseInsensitive) != nil }
    }

    /// Module names of every `import` line, including `@testable import X` and `import struct X.Y`.
    static func importedModules(in text: String) -> [String] {
        let pattern = #/^\s*(?:@[A-Za-z_]+(?:\([^)]*\))?\s+)*import\s+(?:(?:class|struct|enum|protocol|func|var|let|typealias)\s+)?([A-Za-z_][A-Za-z0-9_]*)/#
        return text.components(separatedBy: "\n").compactMap { line in
            line.firstMatch(of: pattern).map { String($0.1) }
        }
    }
}

final class WatchBridgeSourceScanTests: XCTestCase {
    /// The wall clock and waiting, banned in sources and tests alike (contract A.8). Spelled in pieces so that
    /// this file passes its own scan.
    private static let clockAndSleepWords = [["Thread.", "sleep"], ["Task.", "sleep"], ["usleep", "("], ["Date", "()"]].map { $0.joined() }
    /// Tests use the public API only and leave no files behind.
    private static let testOnlyBannedWords = [["@test", "able"], ["NSTemporary", "Directory"], ["temporary", "Directory"]].map { $0.joined() }

    // MARK: No Watch framework yet

    func testNoSourceFileNamesAWatchFrameworkOrAnyOtherWayOffTheDevice() throws {
        let sources = try PackageFiles.swiftFiles(under: "Sources")
        XCTAssertGreaterThanOrEqual(sources.count, 21, "the scan found the sources")
        for file in sources {
            XCTAssertFalse(file.contents.isEmpty, file.path)
            // Whole file, comments included.
            XCTAssertEqual(WatchBridgeSourceScan.hits(in: file.contents, symbols: WatchBridgeSourceScan.watchFrameworkSymbols), [], file.path)
            XCTAssertEqual(WatchBridgeSourceScan.hits(in: file.contents, symbols: WatchBridgeSourceScan.networkSymbols), [], file.path)
            XCTAssertEqual(WatchBridgeSourceScan.hits(in: file.contents, symbols: WatchBridgeSourceScan.forbiddenTopics), [], file.path)
        }
    }

    /// Contract B2: WatchBridge may depend on Core only. An import allow-list also rules out every Apple
    /// framework that could send anything, however the import is written.
    func testSourcesImportOnlyCoreAndFoundation() throws {
        var seen = Set<String>()
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            let modules = WatchBridgeSourceScan.importedModules(in: file.contents)
            XCTAssertTrue(Set(modules).isSubset(of: ["Core", "Foundation"]), "\(file.path) imports \(modules)")
            seen.formUnion(modules)
        }
        XCTAssertEqual(seen, ["Core", "Foundation"], "the scan read the import lines")
    }

    /// No platform adapter exists yet: everything in this package is compiled and tested on Linux.
    func testNoSourceFileIsCompiledForOnePlatformOnly() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertNil(file.code.range(of: "#if"), "\(file.path) has a conditional block")
            XCTAssertNil(file.code.range(of: "canImport"), file.path)
            XCTAssertNil(file.code.range(of: "#available"), file.path)
        }
    }

    // MARK: Manifest and house rules

    /// Contract A.5, A.6, A.11 and B2: tools 6.0, Swift 6 mode, the three platforms, and Core as the only
    /// dependency, by local path.
    func testManifestFollowsTheContract() throws {
        let manifest = try PackageFiles.manifest().contents
        XCTAssertTrue(manifest.hasPrefix("// swift-tools-version: 6.0\n"))
        XCTAssertNotNil(manifest.range(of: "swiftLanguageModes: [.v6]"))
        XCTAssertNotNil(manifest.range(of: "platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)]"))
        XCTAssertNotNil(manifest.range(of: #"name: "WatchBridge""#))
        XCTAssertNotNil(manifest.range(of: #".library(name: "WatchBridge", targets: ["WatchBridge"])"#))

        let packages = manifest.matches(of: #/\.package\(([^)]*)\)/#).map { String($0.1) }
        XCTAssertEqual(packages, [#"path: "../Core""#])
        XCTAssertNil(manifest.range(of: "url:"))
        let products = Set(manifest.matches(of: #/\.product\(name: "([A-Za-z]+)", package: "([A-Za-z]+)"\)/#).map { "\($0.1)/\($0.2)" })
        XCTAssertEqual(products, ["Core/Core"])
        XCTAssertNil(manifest.range(of: "unsafeFlags"))
        XCTAssertEqual(WatchBridgeSourceScan.hits(in: manifest), [])
    }

    /// Contract A.5: no global mutable state and no escape hatches. `@unchecked Sendable` only on the one
    /// lock-protected class, with the comment that says what protects it.
    func testSourcesUseNoEscapeHatchesOrCrashingShortcuts() throws {
        var uncheckedSendable: [String] = []
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            let code = file.code
            for banned in ["nonisolated(unsafe)", "try!", "fatalError(", "preconditionFailure(", "precondition(", "assert(", "as!",
                           "@preconcurrency", "unsafeBitCast", "Unmanaged", "static var shared", "static let shared",
                           "UserDefaults", "FileManager", "DispatchQueue", "print("] + Self.clockAndSleepWords {
                XCTAssertNil(code.range(of: banned), "\(file.path) uses \(banned)")
            }
            XCTAssertEqual(code.matches(of: #/\bstatic\s+var\s+\w+\s*(?::[^={]+)?=/#).map { String($0.0) }, [], "\(file.path) has a stored static var")
            XCTAssertEqual(code.matches(of: #/[A-Za-z0-9_\)\]]!(?:[\s\.\),\]]|$)/#.anchorsMatchLineEndings()).map { String($0.0) }, [],
                           "\(file.path) force-unwraps")
            if code.contains("@unchecked") { uncheckedSendable.append(file.path) }
        }
        XCTAssertEqual(uncheckedSendable, ["Sources/WatchBridge/Transport/LoopbackLink.swift"])
        let link = try PackageFiles.file("Sources/WatchBridge/Transport/LoopbackLink.swift").contents
        XCTAssertNotNil(link.range(of: "// @unchecked Sendable:"), "the comment that says what protects the state")
        XCTAssertNotNil(link.range(of: "NSLock()"))
    }

    /// Contract A.9: "No type may share its module's name."
    func testNoTypeIsNamedAfterTheModule() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertEqual(file.code.matches(of: #/\b(?:struct|class|enum|actor|protocol|typealias)\s+WatchBridge\b/#).map { String($0.0) }, [],
                           "\(file.path) declares a type named after the module")
        }
    }

    /// Contract A.10: "One primary type per file, files under ~300 lines."
    func testSourceFilesAreSmall() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertLessThanOrEqual(file.contents.components(separatedBy: "\n").count, 300, file.path)
        }
    }

    /// Contract A.11 copy rules. This package has no text for the runner at all, and to keep it that way none of
    /// the banned words may appear anywhere in its sources, comments included.
    func testSourcesContainNoneOfTheBannedCopyWords() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertEqual(CopySafety.violations(in: file.contents), [], file.path)
        }
    }

    /// Contract A.8 and A.11: the tests reach for nothing off the device either, and use XCTest only.
    func testTestsImportOnlyWhatTheyMayAndNameNoWatchFramework() throws {
        let tests = try PackageFiles.swiftFiles(under: "Tests")
        XCTAssertTrue(tests.contains { $0.path == "Tests/WatchBridgeTests/WatchBridgeSourceScanTests.swift" }, "this file was not scanned")
        XCTAssertGreaterThanOrEqual(tests.count, 12)
        for file in tests {
            XCTAssertEqual(WatchBridgeSourceScan.hits(in: file.contents, symbols: WatchBridgeSourceScan.watchFrameworkSymbols), [], file.path)
            XCTAssertEqual(WatchBridgeSourceScan.hits(in: file.contents, symbols: WatchBridgeSourceScan.networkSymbols), [], file.path)
            let modules = Set(WatchBridgeSourceScan.importedModules(in: file.contents))
            XCTAssertTrue(modules.isSubset(of: ["WatchBridge", "Core", "Foundation", "XCTest"]), "\(file.path) imports \(modules)")
            for word in Self.clockAndSleepWords + Self.testOnlyBannedWords {
                XCTAssertNil(file.code.range(of: word), "\(file.path) uses \(word)")
            }
        }
    }

    // MARK: The scanner itself is checked

    func testTheScannerFindsWhatItLooksFor() {
        for symbol in WatchBridgeSourceScan.all {
            XCTAssertEqual(WatchBridgeSourceScan.hits(in: "let x = 1\n    // \(symbol.uppercased()) hidden in a comment\n", symbols: [symbol]), [symbol], symbol)
            XCTAssertEqual(WatchBridgeSourceScan.hits(in: "prefix" + symbol + "suffix", symbols: [symbol]), [symbol])
        }
        XCTAssertEqual(WatchBridgeSourceScan.hits(in: "import Core\nimport Foundation\npublic enum WatchRemoteCommand { case arm }\n"), [])

        let framework = "Watch" + "Connectivity"
        let imports = [
            "import Core",
            "@test" + "able import WatchBridge",
            "@preconcurrency import " + framework,
            "  import class " + framework + ".Something",
            "// import Commented",
            "let important = 1",
        ].joined(separator: "\n")
        XCTAssertEqual(WatchBridgeSourceScan.importedModules(in: imports), ["Core", "WatchBridge", framework, framework])
    }

    func testTheForceUnwrapPatternFindsForceUnwrapsAndNothingElse() {
        let pattern = #/[A-Za-z0-9_\)\]]!(?:[\s\.\),\]]|$)/#.anchorsMatchLineEndings()
        for line in ["let a = b!", "use(c!)", "d!.e", "f()!.g", "h[0]!", "[i!, j]"] {
            XCTAssertFalse(line.matches(of: pattern).isEmpty, line)
        }
        for line in ["if a != b {", "guard !isClosed else {", "if !isConnected { return }", "let ok = !x", "isReady && !blocking.isEmpty"] {
            XCTAssertTrue(line.matches(of: pattern).isEmpty, line)
        }
    }

    func testCommentsAreLeftOutOfTheCodeView() {
        let file = PackageFiles.File(path: "x.swift", contents: "// try! in a comment\nlet a = 1 // try! trailing\n    /// try! doc\nlet b = 2\n")
        XCTAssertEqual(file.codeLines, ["let a = 1 ", "let b = 2", ""])
        XCTAssertNil(file.code.range(of: "try!"))
    }
}
