import Core
import Foundation
import XCTest
@testable import Entitlements

/// Contract Part A rules that no compiler run on Linux can check for this package, checked by reading the
/// sources: documentation on public API (A.10), type names that would break the app when it imports several
/// modules (A.9, B6), allowed imports (B2), Swift 6.0 syntax only (A.5) and copy written inline (A.11).
final class PublicSurfaceTests: XCTestCase {
    private func matches(_ pattern: String, in text: String, group: Int = 1) throws -> [String] {
        let regex = try NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        return regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)).compactMap { match in
            Range(match.range(at: group), in: text).map { String(text[$0]) }
        }
    }

    /// Top-level public type names declared in `sources`.
    private func publicTypeNames(in sources: [(path: String, text: String)]) throws -> [String] {
        try sources.flatMap { file in
            try matches(#"^public\s+(?:final\s+|indirect\s+)?(?:struct|enum|class|actor|protocol|typealias)\s+([A-Za-z_]\w*)"#, in: file.text)
        }
    }

    // MARK: A.10 — public API has doc comments

    /// Every `public` declaration and every enum case in the sources is preceded by a `///` comment
    /// (attributes such as `@discardableResult` may sit in between).
    func testEveryPublicDeclarationAndEnumCaseHasADocComment() throws {
        var undocumented: [String] = []
        var checked = 0
        for file in try ReviewPaths.packageSources() {
            let lines = file.text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let isPublic = trimmed.hasPrefix("public ")
                let isEnumCase = trimmed.range(of: #"^case\s+[A-Za-z_]\w*(\s*(=|\().*)?$"#, options: .regularExpression) != nil
                    && !trimmed.hasSuffix(":")
                guard isPublic || isEnumCase else { continue }
                checked += 1
                var previous = index - 1
                while previous >= 0, lines[previous].trimmingCharacters(in: .whitespaces).hasPrefix("@") { previous -= 1 }
                let before = previous >= 0 ? lines[previous].trimmingCharacters(in: .whitespaces) : ""
                if !before.hasPrefix("///") { undocumented.append("\(file.path):\(index + 1): \(trimmed)") }
            }
        }
        XCTAssertGreaterThan(checked, 200, "the scan found the package's declarations")
        XCTAssertEqual(undocumented, [], "public API without a doc comment")
    }

    // MARK: A.9, B6 — names

    func testNoTypeSharesTheModulesName() throws {
        for file in try ReviewPaths.packageSources() {
            let names = try matches(#"\b(?:struct|enum|class|actor|protocol|typealias)\s+([A-Za-z_]\w*)"#, in: file.text)
            XCTAssertFalse(names.contains("Entitlements"), file.path)
        }
    }

    /// The app imports every package. A public type here that has the name of a public type in Core, or of a
    /// top-level StoreKit type, compiles alone and is ambiguous there. (StoreKit's list: its top-level structs,
    /// enums and type aliases as documented on 2026-11-29 — `SubscriptionPeriod` is the one this package used to
    /// declare, an alias StoreKit added with the iOS 18.4 SDK.)
    func testNoPublicTypeNameClashesWithCoreOrStoreKit() throws {
        let ours = try publicTypeNames(in: try ReviewPaths.packageSources())
        XCTAssertGreaterThan(ours.count, 25)
        XCTAssertEqual(Set(ours).count, ours.count, "no name is declared twice")

        let storeKit: Set<String> = [
            "Product", "Transaction", "AppStore", "AppTransaction", "Storefront", "VerificationResult", "StoreKitError", "Message",
            "SubscriptionInfo", "SubscriptionStatus", "SubscriptionPeriod", "PurchaseAction", "StoreView", "ProductView",
            "SubscriptionStoreView", "SubscriptionOfferView", "SubscriptionOptionGroup", "ProductViewStyle",
            "EntitlementTaskState", "ExternalPurchase", "ExternalPurchaseLink", "ExternalLinkAccount", "AdvancedCommerceProduct",
        ]
        XCTAssertEqual(Set(ours).intersection(storeKit), [], "clashes with a top-level StoreKit name")

        let coreDirectory = ReviewPaths.packageRoot().deletingLastPathComponent().appendingPathComponent("Core/Sources/Core")
        guard FileManager.default.fileExists(atPath: coreDirectory.path) else {
            throw XCTSkip("Core's sources are not next to this package")
        }
        let core = Set(try publicTypeNames(in: try ReviewPaths.swiftFiles(under: coreDirectory)))
        XCTAssertGreaterThan(core.count, 50)
        XCTAssertEqual(Set(ours).intersection(core), [], "clashes with a public Core type")
    }

    // MARK: B2 — dependencies

    func testSourcesImportOnlyFoundationCoreAndStoreKit() throws {
        var imported: Set<String> = []
        for file in try ReviewPaths.packageSources() {
            imported.formUnion(try matches(#"^\s*(?:@\w+\s+)*import\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?([A-Za-z_]\w*)"#, in: file.text))
        }
        XCTAssertEqual(imported, ["Foundation", "Core", "StoreKit"])
    }

    func testTheManifestFollowsTheContract() throws {
        let manifest = try String(contentsOf: ReviewPaths.packageRoot().appendingPathComponent("Package.swift"), encoding: .utf8)
        XCTAssertTrue(manifest.hasPrefix("// swift-tools-version: 6.0\n"))
        XCTAssertTrue(manifest.contains("platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)]"))
        XCTAssertTrue(manifest.contains("swiftLanguageModes: [.v6]"))
        // Only sibling local packages, and of those only Core (plus FormlineResources, which tests may use).
        XCTAssertEqual(try matches(#"\.package\(\s*(url|path|id)\s*:"#, in: manifest), ["path"])
        let paths = try matches(#"\.package\(\s*path:\s*"([^"]+)""#, in: manifest)
        XCTAssertTrue(Set(paths).isSubset(of: ["../Core", "../../Resources"]), "\(paths)")
        XCTAssertTrue(paths.contains("../Core"))
        XCTAssertFalse(manifest.contains("unsafeFlags"))
    }

    // MARK: A.5 — language

    /// The macOS CI compiler may be older than the Linux one. A trailing comma in an argument or parameter list
    /// is the Swift 6.1 feature most easily written by accident; array and dictionary literals may keep theirs.
    func testNoTrailingCommaBeforeAClosingParenthesis() throws {
        let testsDirectory = ReviewPaths.packageRoot().appendingPathComponent("Tests")
        let files = try ReviewPaths.packageSources() + (try ReviewPaths.swiftFiles(under: testsDirectory))
        XCTAssertGreaterThan(files.count, 35)
        for file in files {
            XCTAssertEqual(try matches(#"(,[ \t]*\n?[ \t]*\))"#, in: file.text), [], file.path)
        }
    }

    /// One lock-protected class is allowed to be `@unchecked Sendable`, with a comment saying what protects it.
    func testTheOnlyUncheckedSendableTypeIsTheLockProtectedBroadcaster() throws {
        var holders: [String] = []
        for file in try ReviewPaths.packageSources() where file.text.contains(": @unchecked Sendable") {
            holders.append(file.path)
            XCTAssertTrue(file.text.contains("/// `@unchecked Sendable`: every stored property is read and written only inside `lock`."))
            XCTAssertTrue(file.text.contains("private let lock = NSLock()"))
            // Nothing is touched outside the lock: every stored `var` is private.
            let storedVariables = try matches(#"^    ((?:private )?var \w+)[:= ]"#, in: file.text).filter { !$0.hasSuffix("current") && !$0.hasSuffix("subscriberCount") }
            XCTAssertFalse(storedVariables.isEmpty)
            for variable in storedVariables {
                XCTAssertTrue(variable.hasPrefix("private var "), "\(variable) is reachable without the lock")
            }
        }
        XCTAssertEqual(holders, ["Providers/EntitlementBroadcaster.swift"])
        for file in try ReviewPaths.packageSources() {
            for banned in ["static let shared", "static var shared", "@MainActor", "@preconcurrency", "@unchecked @Sendable"] {
                XCTAssertFalse(file.text.contains(banned), "\(file.path) contains \(banned)")
            }
        }
    }

    // MARK: A.11 — copy written inline

    /// Every string literal in the files that hold user-facing copy passes Core's `CopySafety` and the paywall
    /// rules — including any string a future edit forgets to add to `PaywallCopy.allStaticCopy`.
    func testEveryStringLiteralInTheCopyFilesPassesTheCopyRules() throws {
        let copyFiles = ["Paywall/PaywallCopy.swift", "Tiers/AppFeature+Copy.swift", "Offers/ProProduct.swift", "Offers/PlanPeriod.swift",
                         "Offers/StorePeriod.swift", "Offers/SubscriptionOffer.swift"]
        let sources = try ReviewPaths.packageSources()
        var literals: [String] = []
        for path in copyFiles {
            let file = try XCTUnwrap(sources.first { $0.path == path }, "missing \(path)")
            let code = file.text.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            literals += try matches(#""((?:[^"\\\n]|\\.)*)""#, in: code)
        }
        XCTAssertGreaterThan(literals.count, 80)
        for literal in literals {
            // Interpolated values (prices, dates, durations) are checked where they are produced.
            let text = literal.replacingOccurrences(of: #"\\\([^)]*\)"#, with: "…", options: .regularExpression)
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
            XCTAssertEqual(PaywallCopyRules.violations(in: text), [], text)
        }
        // The list of fixed copy is complete: every literal sentence of PaywallCopy is in `allStaticCopy`.
        let paywallCopy = try XCTUnwrap(sources.first { $0.path == "Paywall/PaywallCopy.swift" }).text
        let fixed = try matches(#"public static let \w+ = "((?:[^"\\\n]|\\.)*)""#, in: paywallCopy)
        XCTAssertGreaterThanOrEqual(fixed.count, 14)
        XCTAssertEqual(Set(fixed).subtracting(PaywallCopy.allStaticCopy), [])
        for error in [EntitlementError.productUnavailable(productID: "x"), .verificationFailed, .purchasesNotAllowed, .storeUnavailable] {
            XCTAssertTrue(PaywallCopy.allStaticCopy.contains(PaywallCopy.message(for: error)), "\(error)")
        }
    }
}
