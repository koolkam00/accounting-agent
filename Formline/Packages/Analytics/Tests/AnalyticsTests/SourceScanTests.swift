import Foundation
import XCTest

/// Text scans for anything that could move data off the device.
///
/// Every symbol below is spelled in pieces, so that this file passes its own scan (and any repo-wide one).
enum NetworkSymbolScan {
    private static func joined(_ pieces: [[String]]) -> [String] {
        pieces.map { $0.joined() }
    }

    /// The five the Analytics task names: the two URL-loading types, the Network framework's connection type,
    /// the import of that framework, and the web scheme.
    static let required = joined([["URL", "Session"], ["URL", "Request"], ["NW", "Connection"], ["import ", "Network"], ["ht", "tp"]])

    /// Other ways out: more of the Network framework, the Core Foundation networking layer and raw sockets, older
    /// URL loading, web views and web sockets, peer-to-peer, iCloud, the Watch link, Bonjour, other URL schemes.
    static let further = joined([
        ["NW", "Listener"], ["NW", "Browser"], ["NW", "PathMonitor"], ["NW", "Endpoint"], ["NW", "Parameters"],
        ["CF", "Network"], ["CF", "Socket"], ["CF", "Stream"], ["NSURL", "Connection"], ["NSURL", "Download"],
        ["Web", "Socket"], ["Web", "Kit"], ["WK", "WebView"], ["Multipeer", "Connectivity"],
        ["Cloud", "Kit"], ["Ubi", "quit"], ["Watch", "Connectivity"], ["WC", "Session"], ["Net", "Service"],
        ["Stream", "Task"], ["get", "addrinfo"], ["sock", "addr"], ["socket", "("], ["ft", "p:"], ["ws", ":/"], ["ws", "s:/"],
    ])

    static var all: [String] { required + further }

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

    /// Calls that load a whole URL's contents in one step; with a remote URL those go out on the wire.
    static func urlLoadingCalls(in text: String) -> [String] {
        text.matches(of: #/\b(?:NS)?(?:Data|String|Dictionary|Array|XMLParser|InputStream)\s*\(\s*(?:contentsOf|url)\s*:/#).map { String($0.0) }
    }
}

final class SourceScanTests: XCTestCase {
    /// Task: "a source scan of this package's Sources proving no networking symbols appear".
    /// Contract C3: "No sink may use the network."
    func testNoNetworkingSymbolAppearsInThisPackagesSources() throws {
        let sources = try PackageFiles.swiftFiles(under: "Sources")
        // The scan is not empty-handed: it saw the files that matter.
        for expected in ["Sinks/LocalAnalyticsSink.swift", "Local/AnalyticsLogFile.swift", "Sinks/NoOpAnalyticsSink.swift",
                         "Sinks/AnalyticsSink.swift", "Events/AnalyticsEvent.swift"] {
            XCTAssertTrue(sources.contains { $0.path == "Sources/Analytics/\(expected)" }, "\(expected) was not scanned")
        }
        XCTAssertGreaterThanOrEqual(sources.count, 14)

        for file in sources {
            XCTAssertFalse(file.contents.isEmpty, file.path)
            // Whole file, comments included.
            XCTAssertEqual(NetworkSymbolScan.hits(in: file.contents, symbols: NetworkSymbolScan.required), [], file.path)
            XCTAssertEqual(NetworkSymbolScan.hits(in: file.contents, symbols: NetworkSymbolScan.further), [], file.path)
        }
    }

    /// Contract B2: Analytics may depend on Core only. An import whitelist also rules out the Network framework
    /// however the import is written.
    func testSourcesImportOnlyCoreAndFoundation() throws {
        var seen = Set<String>()
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            let modules = NetworkSymbolScan.importedModules(in: file.contents)
            XCTAssertTrue(Set(modules).isSubset(of: ["Core", "Foundation"]), "\(file.path) imports \(modules)")
            seen.formUnion(modules)
        }
        XCTAssertEqual(seen, ["Core", "Foundation"], "the scan read the import lines")
    }

    /// The log is read through a file handle, never by handing a URL to a type that would also fetch a remote one.
    func testSourcesNeverLoadTheContentsOfAURLInOneStep() throws {
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertEqual(NetworkSymbolScan.urlLoadingCalls(in: file.contents), [], file.path)
        }
    }

    /// Contract A.8: tests use no network either. Contract A.11: no third-party dependencies.
    func testTestsAndManifestAreFreeOfNetworkingSymbolsToo() throws {
        let tests = try PackageFiles.swiftFiles(under: "Tests")
        XCTAssertTrue(tests.contains { $0.path == "Tests/AnalyticsTests/SourceScanTests.swift" }, "this file was not scanned")
        for file in tests + [try PackageFiles.manifest()] {
            XCTAssertEqual(NetworkSymbolScan.hits(in: file.contents), [], file.path)
        }
        for file in tests {
            let modules = Set(NetworkSymbolScan.importedModules(in: file.contents))
            XCTAssertTrue(modules.isSubset(of: ["Analytics", "Core", "Foundation", "XCTest"]), "\(file.path) imports \(modules)")
        }
    }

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
    }

    /// Contract A.5: no global mutable state, no escape hatches; `@unchecked Sendable` only on the lock-protected sink.
    func testSourcesUseNoConcurrencyEscapeHatchesOrCrashingShortcuts() throws {
        var uncheckedSendable: [String] = []
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            let code = file.codeLines.joined(separator: "\n")
            for banned in ["nonisolated(unsafe)", "try!", "fatalError(", "preconditionFailure(", "as!", "@preconcurrency", "static var shared", "static let shared"] {
                XCTAssertNil(code.range(of: banned), "\(file.path) uses \(banned)")
            }
            XCTAssertEqual(code.matches(of: #/\bstatic\s+var\s+\w+\s*(?::[^={]+)?=/#).map { String($0.0) }, [], "\(file.path) has a stored static var")
            if code.contains("@unchecked Sendable") { uncheckedSendable.append(file.path) }
        }
        XCTAssertEqual(uncheckedSendable, ["Sources/Analytics/Sinks/LocalAnalyticsSink.swift"])
        let sink = try PackageFiles.file("Sources/Analytics/Sinks/LocalAnalyticsSink.swift").contents
        XCTAssertNotNil(sink.range(of: "// @unchecked Sendable:"), "the comment that says what protects the state")
        XCTAssertNotNil(sink.range(of: "NSLock()"))
    }

    // MARK: The scanner itself is checked

    func testTheScannerFindsEverySymbolItLooksFor() {
        XCTAssertEqual(NetworkSymbolScan.required.count, 5)
        for symbol in NetworkSymbolScan.all {
            XCTAssertEqual(NetworkSymbolScan.hits(in: "let x = 1\n    // \(symbol.uppercased()) hidden in a comment\n"), [symbol], symbol)
            XCTAssertEqual(NetworkSymbolScan.hits(in: "prefix" + symbol + "suffix", symbols: [symbol]), [symbol])
        }
        XCTAssertEqual(NetworkSymbolScan.hits(in: "import Core\nimport Foundation\nlet handle = try FileHandle(forReadingFrom: url)\n"), [])

        let network = "Net" + "work"
        let imports = [
            "import Foundation",
            "@testable import Analytics",
            "@preconcurrency import " + network,
            "  import struct " + network + ".Something",
            "import    " + network,
            "// import Commented",
            "let important = 1",
        ].joined(separator: "\n")
        XCTAssertEqual(NetworkSymbolScan.importedModules(in: imports), ["Foundation", "Analytics", network, network, network])

        let loads = """
        let a = try Data(contentsOf: url)
        let b = try String(contentsOf: url, encoding: .utf8)
        let c = NSData(contentsOf: url)
        let d = InputStream(url: url)
        try handle.write(contentsOf: payload)
        let e = Data(line)
        """
        XCTAssertEqual(NetworkSymbolScan.urlLoadingCalls(in: loads).count, 4)
    }
}
