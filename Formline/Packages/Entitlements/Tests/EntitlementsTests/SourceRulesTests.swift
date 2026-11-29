import Foundation
import XCTest

/// Rules about this package's own source files that the Linux build cannot check by compiling, because the
/// StoreKit adapter is not compiled here (contract A.7 and A.11).
final class SourceRulesTests: XCTestCase {
    private struct SourceFile {
        var name: String
        var text: String
    }

    /// Every `.swift` file under `Sources/Entitlements`, found by walking up from this test file.
    private func sourceFiles(from filePath: String = #filePath) throws -> [SourceFile] {
        let packageRoot = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()   // EntitlementsTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // Entitlements
        let sources = packageRoot.appendingPathComponent("Sources/Entitlements")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var files: [SourceFile] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append(SourceFile(name: url.lastPathComponent, text: try String(contentsOf: url, encoding: .utf8)))
        }
        return files.sorted { $0.name < $1.name }
    }

    /// Task rule: "`StoreKitEntitlementProvider` — StoreKit 2, whole file in `#if canImport(StoreKit) && os(iOS)`".
    func testTheStoreKitAdapterIsWhollyInsideItsPlatformGate() throws {
        let adapter = try XCTUnwrap(try sourceFiles().first { $0.name == "StoreKitEntitlementProvider.swift" })
        let lines = adapter.text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        XCTAssertEqual(lines.first, "#if canImport(StoreKit) && os(iOS)")
        XCTAssertEqual(lines.last, "#endif")
        XCTAssertEqual(lines.filter { $0.hasPrefix("#if") }.count, 1)
        XCTAssertEqual(lines.filter { $0.hasPrefix("#endif") }.count, 1)
    }

    func testOnlyTheAdapterImportsStoreKit() throws {
        let files = try sourceFiles()
        XCTAssertGreaterThan(files.count, 15)
        let importers = files.filter { $0.text.contains("import StoreKit") }.map(\.name)
        XCTAssertEqual(importers, ["StoreKitEntitlementProvider.swift"])
    }

    /// Task rule: "unverified transactions never grant Pro." The adapter may finish a transaction only after
    /// matching it as `.verified`, and must hand unverified ones to the resolver marked as such.
    func testTheAdapterHandsVerificationToTheResolver() throws {
        let adapter = try XCTUnwrap(try sourceFiles().first { $0.name == "StoreKitEntitlementProvider.swift" }).text
        XCTAssertTrue(adapter.contains("describe(transaction, isVerified: false)"))
        XCTAssertTrue(adapter.contains("EntitlementResolver.state(from:"))
        XCTAssertTrue(adapter.contains("OfferCatalog.paywallOffers(from:"))
        XCTAssertTrue(adapter.contains("throw EntitlementError.verificationFailed"))
        XCTAssertFalse(adapter.contains("unsafePayloadValue"), "never read an unverified payload as if it were verified")
        for api in ["Product.products(for:", "product.purchase()", "Transaction.currentEntitlements", "Transaction.updates", "AppStore.sync()"] {
            XCTAssertTrue(adapter.contains(api), "the adapter should use \(api)")
        }
        // Every `finish()` on a transaction sits behind a `.verified` match.
        let finishCount = adapter.components(separatedBy: "transaction.finish()").count - 1
        let verifiedMatchCount = adapter.components(separatedBy: "case .verified(let transaction) =").count - 1
        XCTAssertEqual(finishCount, 2)
        XCTAssertGreaterThanOrEqual(verifiedMatchCount, finishCount)
    }

    /// Contract A.11: no network code, no audio input, no tracking, no pronation identifiers; A.5: no force-try,
    /// no `fatalError`, no `nonisolated(unsafe)`.
    func testSourcesContainNothingForbidden() throws {
        let forbidden = [
            "URLSession", "URLRequest", "NWConnection", "import Network", "CFSocket",
            "AVCaptureAudio", "AVAudioSession", "NSMicrophoneUsageDescription", "microphone",
            "ASIdentifierManager", "ATTrackingManager", "AdSupport",
            "pronation", "rearfoot",
            "try!", "fatalError(", "nonisolated(unsafe)", "DispatchQueue", "Thread.sleep", "Date()",
        ]
        for file in try sourceFiles() {
            for token in forbidden {
                XCTAssertNil(file.text.range(of: token, options: .caseInsensitive), "\(file.name) contains \(token)")
            }
        }
    }

    func testEverySourceFileStaysSmall() throws {
        for file in try sourceFiles() {
            let lineCount = file.text.split(separator: "\n", omittingEmptySubsequences: false).count
            XCTAssertLessThanOrEqual(lineCount, 300, "\(file.name) has \(lineCount) lines")
        }
    }
}
