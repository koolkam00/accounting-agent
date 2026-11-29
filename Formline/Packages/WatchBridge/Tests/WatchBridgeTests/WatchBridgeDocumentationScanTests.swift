import Foundation
import XCTest

/// Contract A.10: "Public API has doc comments." A text scan of the sources: every `public` declaration, and
/// every case of an enum outside the private `CodingKeys`, has a `///` line directly above it.
final class WatchBridgeDocumentationScanTests: XCTestCase {
    /// Declarations in `source` that lack a doc comment, as "line number: text".
    static func undocumented(in source: String) -> [String] {
        var missing: [String] = []
        var lastMeaningfulLine = ""
        var codingKeysIndent: Int?
        for (index, line) in source.components(separatedBy: "\n").enumerated() {
            let text = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix { $0 == " " }.count
            if text.isEmpty { continue }
            if let keysIndent = codingKeysIndent {
                // Inside `enum CodingKeys { … }`: wire key names, not API.
                if text == "}" && indent == keysIndent { codingKeysIndent = nil }
                continue
            }
            if text.hasPrefix("enum CodingKeys") {
                codingKeysIndent = indent
                continue
            }
            let isPublic = text.hasPrefix("public ")
            let isCase = text.wholeMatch(of: #/case [a-z][A-Za-z0-9]*(\(.*\))?/#) != nil
            if (isPublic || isCase) && !lastMeaningfulLine.hasPrefix("///") {
                missing.append("\(index + 1): \(text)")
            }
            // An attribute on its own line sits between a doc comment and its declaration.
            if !text.hasPrefix("@") { lastMeaningfulLine = text }
        }
        return missing
    }

    func testEveryPublicDeclarationAndEveryCaseHasADocComment() throws {
        var declarations = 0
        for file in try PackageFiles.swiftFiles(under: "Sources") {
            XCTAssertEqual(Self.undocumented(in: file.contents), [], file.path)
            declarations += file.contents.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("public ") }.count
        }
        XCTAssertGreaterThan(declarations, 60, "the scan read the public declarations")
    }

    func testTheScanFindsAMissingDocComment() {
        let source = """
        /// Documented.
        public struct Documented {
            /// Documented.
            public var a: Int
            public var b: Int

            /// Documented.
            @discardableResult
            public func c() -> Int { 1 }
        }
        public enum Bare {
            /// Documented.
            case one
            case two(Int)
            // An ordinary comment is not a doc comment.
            case three
            enum CodingKeys: String, CodingKey {
                case wireKey
            }
            func f(_ x: Bare) -> Int {
                switch x {
                case .one: 1
                case .two(let n): n
                case .three: 3
                }
            }
        }
        """
        XCTAssertEqual(Self.undocumented(in: source), [
            "5: public var b: Int", "11: public enum Bare {", "14: case two(Int)", "16: case three",
        ])
    }
}
