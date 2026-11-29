import Foundation
import XCTest

/// Text scans for the design rules that no run-time test can see, because breaking them still compiles and
/// changes no answer today: who may make a `SyncPlan`, and that nothing has a quiet default.
/// Also the scanner's own checks for the import and catch-all forms it has to recognise.
final class SyncDesignRuleScanTests: XCTestCase {
    private let planFile = "Sources/Sync/Planning/SyncPlan.swift"
    private let plannerFile = "Sources/Sync/Planning/SyncPlanner.swift"

    // MARK: Only the planner makes a plan

    /// "An engine takes a plan, and only the planner can make one": `SyncPlan` has no initializer or factory
    /// that code outside the package could call.
    func testAPlanHasNoInitializerVisibleOutsideThePackage() throws {
        let code = try PackageFiles.file(planFile).code
        XCTAssertEqual(code.matches(of: #/\b(?:public|package|open)\s+(?:convenience\s+)?init\b/#).map { String($0.0) }, [],
                       "SyncPlan must not have a public initializer")
        XCTAssertEqual(code.matches(of: #/\b(?:public|package|open)\s+static\s+(?:func|let|var)\b/#).map { String($0.0) }, [],
                       "SyncPlan must not have a public factory")
        XCTAssertEqual(code.matches(of: #/\b(?:Codable|Decodable)\b/#).map { String($0.0) }, [], "a decodable plan could be made without the planner")
        // Its lists cannot be changed after the planner filled them.
        XCTAssertEqual(code.matches(of: #/\bvar\s+(?:recordsToSend|withheld)\b/#).map { String($0.0) }, [])
        XCTAssertNotNil(code.range(of: "public let recordsToSend: [SyncRecordReference]"))
        XCTAssertNotNil(code.range(of: "public let withheld: [WithheldRecord]"))
    }

    func testOnlyThePlannerConstructsOrReturnsAPlan() throws {
        var constructing: [String] = []
        var returning: [String] = []
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            if !file.code.matches(of: #/\bSyncPlan\s*(?:\.init\s*)?\(/#).isEmpty { constructing.append(file.path) }
            if !file.code.matches(of: #/->\s*(?:\[\s*)?SyncPlan\b/#).isEmpty { returning.append(file.path) }
        }
        XCTAssertEqual(constructing, [plannerFile], "a plan is constructed outside SyncPlanner")
        XCTAssertEqual(returning, [plannerFile], "a plan is returned by something other than SyncPlanner")
    }

    /// "There is deliberately no default value: pass the app's snapshot." No initializer in the planning or
    /// policy code may fall back to a flag snapshot of its own.
    func testNothingFallsBackToAFlagSnapshotOfItsOwn() throws {
        let planner = try PackageFiles.file(plannerFile).code
        XCTAssertNotNil(planner.range(of: "public init(flags: FeatureFlags) {"), "the planner takes its flags with no default")
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertEqual(file.code.matches(of: #/FeatureFlags\s*=/#).map { String($0.0) }, [], "\(file.path) gives a FeatureFlags parameter a default")
            XCTAssertEqual(file.code.matches(of: #/\.defaults\b|FeatureFlags\s*\(/#).map { String($0.0) }, [], "\(file.path) makes its own flag snapshot")
        }
    }

    /// The mapping reads the flags in exactly one place, and that place asks for the gating flag.
    func testTheFlagsAreReadInExactlyOnePlace() throws {
        var reads: [String] = []
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            for match in file.code.matches(of: #/\.isEnabled\s*\(([^)]*)\)|\.overrides\b|\.allows\s*\(/#) {
                reads.append("\(file.path): \(match.0)")
            }
        }
        XCTAssertEqual(reads, ["Sources/Sync/Policy/SyncMapping.swift: .isEnabled(gatingFlag)"])
    }

    // MARK: The scanner recognises what it has to

    /// Swift 6 lets an import carry an access level. The allow-list must see those too, and a second import
    /// after a semicolon.
    func testTheImportScanSeesAccessLevelsAttributesAndSecondStatements() {
        let module = "Dis" + "patch"
        let lines = [
            "internal import " + module,
            "public import " + module,
            "private import struct " + module + ".Thing",
            "@_exported public import " + module,
            "public @preconcurrency import " + module,
            "import Core;" + " import " + module,
            "import Core // then; " + "import Commented",
            "    fileprivate import " + module,
            "let imported = 1; let importer = 2",
            "// internal import Commented",
        ]
        XCTAssertEqual(SyncSourceScan.importedModules(in: lines.joined(separator: "\n")),
                       [module, module, module, module, module, "Core", module, "Core", module])
    }

    func testTheCatchAllScanSeesPatternsThatMatchAnything() {
        let swallowing = [
            "case _:", "case  _ :", "case _ where kind.isPersonalHealthInformation:", "case (_):",
            "case let other:", "case  let   other :", "case var other:", "case let other where true:",
            "case .session, _:", "case .session,\n     _:", "case .session,\n     _ where true:",
            "default:", "@unknown default:",
        ]
        for clause in swallowing {
            XCTAssertEqual(SyncSourceScan.catchAllClauses(in: "switch kind {\n\(clause)\n    .whenSessionSyncIsOn\n}").count, 1, clause)
        }
        let harmless = [
            "case .never(let reason): reason",
            "case .deviceOnly(let reason): .never(reason)",
            "case .session, .sessionVideo, .poseTrack:",
            "if case let .never(reason) = policy {",
            "guard case .allowed = policy else { return }",
            "let caseless = FeatureFlags.defaults",
        ]
        for line in harmless {
            XCTAssertEqual(SyncSourceScan.catchAllClauses(in: line), [], line)
        }
    }
}
