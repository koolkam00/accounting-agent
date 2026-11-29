import XCTest
@testable import Store

/// Rules about the source text itself, checked by reading the files. They run on every platform, including the
/// ones where the SwiftData half is never compiled.
final class SourcePolicyScanTests: XCTestCase {
    private struct SourceFile {
        let folder: String
        let name: String
        let lines: [String]
    }

    private func sourceFiles() throws -> [SourceFile] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Store", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        var files: [SourceFile] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            files.append(SourceFile(folder: url.deletingLastPathComponent().lastPathComponent, name: url.lastPathComponent,
                                    lines: text.components(separatedBy: "\n")))
        }
        return files.sorted { $0.name < $1.name }
    }

    /// Code of a line without its `//` comment.
    private func code(_ line: String) -> String {
        guard let comment = line.range(of: "//") else { return line }
        return String(line[line.startIndex..<comment.lowerBound])
    }

    /// Names of the requirements of every protocol declared in the package (`func name(` inside a protocol body).
    private func protocolRequirementNames(in files: [SourceFile]) -> Set<String> {
        var names: Set<String> = []
        for file in files {
            var insideProtocol = false
            for line in file.lines {
                if line.hasPrefix("public protocol ") { insideProtocol = true }
                if line == "}" { insideProtocol = false }
                guard insideProtocol, let function = line.range(of: "func ") else { continue }
                let rest = line[function.upperBound...]
                if let parenthesis = rest.firstIndex(of: "(") { names.insert(String(rest[rest.startIndex..<parenthesis])) }
            }
        }
        return names
    }

    /// Contract A.10: "Public API has doc comments." Every `public` declaration carries a `///` comment. The one
    /// exemption: the in-memory repositories' implementations of protocol requirements, which are documented
    /// where the requirement is declared.
    func testEveryPublicDeclarationHasADocComment() throws {
        let files = try sourceFiles()
        XCTAssertGreaterThanOrEqual(files.count, 50, "the sources were not found")
        let requirements = protocolRequirementNames(in: files)
        XCTAssertTrue(requirements.isSuperset(of: ["save", "sessions", "referencedMediaFiles", "recordCounts", "deleteAll", "replacePatterns"]))

        var checked = 0
        var undocumented: [String] = []
        for file in files {
            for (index, line) in file.lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("public "), !trimmed.hasPrefix("public extension ") else { continue }
                checked += 1
                if file.folder == "InMemory", let function = trimmed.range(of: "func "),
                   let parenthesis = trimmed[function.upperBound...].firstIndex(of: "("),
                   requirements.contains(String(trimmed[function.upperBound..<parenthesis])) {
                    continue
                }
                var previous = index - 1
                while previous >= 0, file.lines[previous].trimmingCharacters(in: .whitespaces).hasPrefix("@") { previous -= 1 }
                let documented = previous >= 0 && file.lines[previous].trimmingCharacters(in: .whitespaces).hasPrefix("///")
                if !documented { undocumented.append("\(file.name):\(index + 1)  \(trimmed)") }
            }
        }
        XCTAssertGreaterThan(checked, 250)
        XCTAssertEqual(undocumented, [], "public declarations without a doc comment")
    }

    /// Every write of a SwiftData repository goes through `saveOrRollBack()`, so a failed save never leaves a
    /// change pending in the model actor's context.
    func testSwiftDataRepositoriesNeverSaveWithoutRollingBackOnFailure() throws {
        let gated = try sourceFiles().filter { $0.folder == "SwiftData" }
        var guardedSaves = 0
        for file in gated {
            let text = file.lines.map(code).joined(separator: "\n")
            let bareSaves = text.components(separatedBy: ".save()").count - 1
            if file.name == "ModelContext+Saving.swift" {
                XCTAssertEqual(text.components(separatedBy: "try save()").count - 1, 1, "the helper is the one place that calls save()")
                XCTAssertTrue(text.contains("rollback()"), "and it rolls back when the save fails")
            } else {
                XCTAssertEqual(bareSaves, 0, "\(file.name) must save through saveOrRollBack()")
                guardedSaves += text.components(separatedBy: "modelContext.saveOrRollBack()").count - 1
            }
        }
        XCTAssertGreaterThanOrEqual(guardedSaves, 20)
    }

    /// Assumption "The SwiftData store narrows, `SessionQuery` decides": predicates are only plain comparisons of a
    /// stored column with a captured value, joined with `&&`. Anything cleverer can compile and still fail when
    /// SwiftData turns it into SQL.
    func testEveryPredicateIsAPlainColumnComparison() throws {
        let term = #"\$0\.\w+ (==|!=) \w+"#
        let allowed = "^ \(term)( && \(term))* $"
        var found = 0
        for file in try sourceFiles() where file.folder == "SwiftData" {
            for line in file.lines.map(code) {
                var rest = Substring(line)
                while let start = rest.range(of: "#Predicate<") {
                    guard let open = rest[start.upperBound...].firstIndex(of: "{"),
                          let close = rest[open...].firstIndex(of: "}") else {
                        XCTFail("\(file.name): a predicate must be written on one line: \(line)")
                        break
                    }
                    let body = String(rest[rest.index(after: open)..<close])
                    XCTAssertNotNil(body.range(of: allowed, options: .regularExpression), "\(file.name): \(body)")
                    found += 1
                    rest = rest[rest.index(after: close)...]
                }
            }
        }
        XCTAssertGreaterThanOrEqual(found, 18, "the predicates were not found")
    }

    /// Nothing in Store reaches for iCloud key-value or document storage, shared defaults, or the capture, Health,
    /// purchase and UI frameworks. (Networking and CloudKit are covered by `SwiftDataSourceScanTests`.)
    func testNoSourceFileUsesStorageThatLeavesTheDeviceOrFrameworksStoreHasNoBusinessWith() throws {
        // Spelled in two halves so this test file never matches a repo-wide scan for the same names.
        let forbidden = ["NSUbiquitous" + "KeyValueStore", "forUbiquity" + "ContainerIdentifier", "setUbiquitous", "User" + "Defaults",
                         "import Health" + "Kit", "HK" + "HealthStore", "import AV" + "Foundation", "AV" + "AudioSession",
                         "import UI" + "Kit", "import Store" + "Kit", "UI" + "Pasteboard", "app" + "Group", "pro" + "nation", "rear" + "foot"]
        for file in try sourceFiles() {
            let text = file.lines.map(code).joined(separator: "\n")
            for name in forbidden {
                XCTAssertFalse(text.contains(name), "\(file.name) must not use \(name)")
            }
        }
    }

    /// Contract A.5: no force unwraps, `try!`, `fatalError`, unchecked sendability or unsafe isolation escapes in
    /// production code.
    func testNoUnsafeShortcutsInProductionCode() throws {
        let patterns = [#"try!"#, #"fatalError\("#, #"preconditionFailure\("#, #"@unchecked"#, #"nonisolated\(unsafe\)"#, #"\bas!"#,
                        #"[\w\)\]]!(\.|\s|\)|,|$)"#, #"@preconcurrency"#, #"DispatchQueue"#, #"Thread\.sleep"#, #"\bDate\(\)"#]
        for file in try sourceFiles() {
            for (index, line) in file.lines.map(code).enumerated() {
                // String literals may contain anything (README text, format examples); only code is checked.
                let withoutStrings = line.replacingOccurrences(of: #""([^"\\]|\\.)*""#, with: "\"\"", options: .regularExpression)
                for pattern in patterns {
                    XCTAssertNil(withoutStrings.range(of: pattern, options: .regularExpression), "\(file.name):\(index + 1) matches \(pattern): \(line)")
                }
            }
        }
    }
}
