import Core
import Foundation
import XCTest
@testable import Coaching

/// Reads Coaching's own source files. The other suites lint the strings the code produces for the inputs they
/// try; this one lints every string literal the code contains, and guards the one file Linux never compiles.
/// Skipped when the sources are not next to the tests (for example in a prebuilt test bundle).
final class SourceGuardIndependentTests: XCTestCase {
    private struct SourceFile {
        let name: String
        let text: String
        var lines: [String] { text.components(separatedBy: "\n") }
        /// Lines that are code, not comments.
        var codeLines: [String] { lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") } }
    }

    private func packageRoot() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func swiftFiles(under directory: URL) throws -> [SourceFile] {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else {
            throw XCTSkip("sources are not available at \(directory.path)")
        }
        var files: [SourceFile] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append(SourceFile(name: url.lastPathComponent, text: try String(contentsOf: url, encoding: .utf8)))
        }
        guard !files.isEmpty else { throw XCTSkip("no sources at \(directory.path)") }
        return files.sorted { $0.name < $1.name }
    }

    private func sources() throws -> [SourceFile] {
        try swiftFiles(under: packageRoot().appendingPathComponent("Sources/Coaching"))
    }

    private func literals(in line: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#) else { return [] }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        return regex.matches(in: line, range: range).compactMap { Range($0.range(at: 1), in: line).map { String(line[$0]) } }
    }

    // MARK: - Copy

    /// Contract A.11: "Lint your copy in a unit test with `CopySafety.violations(in:)`." Every string literal in
    /// the package's sources, reachable from a test input or not. The file that holds the lint's own patterns
    /// is the one exception.
    func testEveryStringLiteralInTheSourcesPassesCopySafety() throws {
        var linted = 0
        for file in try sources() where file.name != "CoachingCopyLint.swift" {
            for line in file.codeLines {
                for literal in literals(in: line) {
                    XCTAssertEqual(CopySafety.violations(in: literal), [], "\(file.name): \(literal)")
                    XCTAssertNil(literal.range(of: #"\b180\b"#, options: .regularExpression), "\(file.name): a fixed cadence in “\(literal)”")
                    linted += 1
                }
            }
        }
        XCTAssertGreaterThan(linted, 300, "the scan found the copy")
    }

    /// Multi-line string literals are not caught by the per-line scan; the only one is the model instructions.
    func testTheModelInstructionsPassTheCopyRules() {
        XCTAssertEqual(CoachingCopyLint.violations(in: SummaryPrompt.instructions).filter { $0 != "score" }, [],
                       "the instructions may name a score only to forbid it")
        XCTAssertTrue(SummaryPrompt.instructions.contains("Never mention a score"))
        XCTAssertTrue(SummaryPrompt.instructions.contains("Do not add numbers"))
    }

    // MARK: - Hard constraints (contract A.5, A.9, A.11, B6)

    func testSourcesUseNoNetworkNoAudioNoWallClockAndNoUnsafeEscapes() throws {
        // Each token is written in two parts so that repo-wide scans for these APIs find only real uses.
        let banned = ["URL" + "Session", "URL" + "Request", "import " + "Network", "NW" + "Connection", "CF" + "Socket",
                      "AV" + "Audio", "AV" + "Capture", "Micro" + "phone", "HK" + "HealthStore", "import " + "HealthKit",
                      "nonisolated" + "(unsafe)", "@" + "unchecked", "try" + "!", "fatal" + "Error(", "precondition" + "Failure(",
                      "Dispatch" + "Queue", "Date" + "()", "Date" + ".now", "User" + "Defaults", "Process" + "Info",
                      "arc4" + "random", ".random" + "(", "print" + "("]
        for file in try sources() {
            for line in file.codeLines {
                for token in banned {
                    XCTAssertFalse(line.contains(token), "\(file.name) uses \(token): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
    }

    /// "No pronation or rearfoot metric, number, or identifier anywhere", and no composite score.
    func testSourcesAndDrillsHoldNoFootRollOrScoreIdentifiers() throws {
        let words = ["pro" + "nat", "supi" + "nat", "rear" + "foot", "formScore", "form_score", "overallScore", "compositeScore"]
        let drillsURL = packageRoot().appendingPathComponent("../../Resources/Drills/drills.json").standardizedFileURL
        guard let drillsText = try? String(contentsOf: drillsURL, encoding: .utf8) else {
            throw XCTSkip("drills.json is not available at \(drillsURL.path)")
        }
        let drills = SourceFile(name: "drills.json", text: drillsText)
        for file in try sources() + [drills] {
            let lowered = file.text.lowercased()
            for word in words {
                XCTAssertFalse(lowered.contains(word.lowercased()), "\(file.name) contains “\(word)”")
            }
        }
    }

    /// "No type may share its module's name", and "never declare a public type whose name already exists as a
    /// public type in Core" (it compiles alone and breaks the app, which imports both).
    func testNoTypeSharesTheModuleNameOrACoreTypeName() throws {
        func declaredTypes(_ files: [SourceFile], publicOnly: Bool) -> Set<String> {
            let pattern = publicOnly ? #"^\s*public\s+(?:final\s+)?(?:struct|enum|class|protocol|actor|typealias)\s+(\w+)"#
                : #"^\s*(?:public\s+|private\s+|fileprivate\s+|internal\s+)?(?:final\s+)?(?:struct|enum|class|protocol|actor|typealias)\s+(\w+)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            var names = Set<String>()
            for line in files.flatMap(\.codeLines) {
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                if let match = regex.firstMatch(in: line, range: range), let found = Range(match.range(at: 1), in: line) {
                    names.insert(String(line[found]))
                }
            }
            return names
        }
        let mine = declaredTypes(try sources(), publicOnly: false)
        XCTAssertGreaterThan(mine.count, 40)
        XCTAssertFalse(mine.contains("Coaching"))
        let core = declaredTypes(try swiftFiles(under: packageRoot().appendingPathComponent("../Core/Sources/Core").standardizedFileURL), publicOnly: true)
        XCTAssertTrue(core.contains("NumberText") && core.contains("UnitFormat") && core.contains("MetricID"), "the Core scan works")
        XCTAssertEqual(mine.intersection(core), [], "Coaching redeclares a Core type")
    }

    func testSourceFilesStaySmall() throws {
        for file in try sources() {
            XCTAssertLessThanOrEqual(file.lines.count, 300, "\(file.name) has \(file.lines.count) lines")
        }
    }

    // MARK: - The file Linux never compiles

    /// Contract A.7: `FoundationModels` is gated at compile time AND at run time. Spec §1: "No server … on-device
    /// Foundation Models when available": only `SystemLanguageModel.default`, never a server-backed model.
    func testFoundationModelsAdapterIsGatedOnDeviceOnlyAndTheOnlyUserOfTheFramework() throws {
        let files = try sources()
        let adapter = try XCTUnwrap(files.first { $0.name == "FoundationModelsSummarizer.swift" })
        let code = adapter.codeLines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        XCTAssertEqual(code.first, "#if canImport(FoundationModels) && os(iOS)", "the whole file is inside the gate")
        XCTAssertEqual(code.last, "#endif")
        XCTAssertTrue(adapter.text.contains("@available(iOS 26.0, *)\npublic struct FoundationModelsSummarizer"))
        XCTAssertTrue(adapter.text.contains("let model = SystemLanguageModel.default"))
        XCTAssertTrue(adapter.text.contains("LanguageModelSession(model: model,"), "the session is given the on-device model explicitly")
        XCTAssertTrue(adapter.text.contains("guard flags.isEnabled(.foundationModelsSummaries) else { return fallback }"))
        XCTAssertTrue(adapter.text.contains("guard case .available = model.availability else { return fallback }"))
        XCTAssertTrue(adapter.text.contains("request.merging(response.content, validator: validator) ?? fallback"))
        for banned in ["PrivateCloudCompute", "Tool", "http", "URL"] {
            XCTAssertFalse(code.joined(separator: "\n").contains(banned), "the adapter must not use \(banned)")
        }
        XCTAssertEqual(files.filter { $0.text.contains("import FoundationModels") }.map(\.name), ["FoundationModelsSummarizer.swift"])

        let factory = try XCTUnwrap(files.first { $0.name == "SummaryProviding.swift" })
        XCTAssertTrue(factory.text.contains("""
                #if canImport(FoundationModels) && os(iOS)
                if flags.isEnabled(.foundationModelsSummaries), #available(iOS 26.0, *) {
                    return FoundationModelsSummarizer(composer: composer, flags: flags)
                }
                #endif
                return TemplatedSummaryProvider(composer: composer)
        """), "the factory checks the flag and the OS before it names the gated type")
    }
}
