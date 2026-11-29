import XCTest

/// A module's own declarations hide same-named ones it imports. A public DesignSystem type named like a
/// public Core type therefore builds here, and is then ambiguous in every file that imports both modules,
/// which the app does. (This is how a second `NumberText` once got in.)
final class PublicNameTests: XCTestCase {
    /// Names of `public` types declared at file scope (column 0), which is where Formline declares them.
    private static func publicTopLevelTypeNames(in files: [SourceFiles.File]) -> Set<String> {
        let pattern = #"(?m)^public\s+(?:final\s+|indirect\s+)*(?:struct|enum|class|protocol|actor|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var names: Set<String> = []
        for file in files {
            let text = file.contents
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in regex.matches(in: text, range: range) {
                if let name = Range(match.range(at: 1), in: text) { names.insert(String(text[name])) }
            }
        }
        return names
    }

    func testNoPublicTypeSharesItsNameWithAPublicCoreType() throws {
        let own = Self.publicTopLevelTypeNames(in: try SourceFiles.all())
        let core = Self.publicTopLevelTypeNames(in: try SourceFiles.sibling(package: "Core"))
        XCTAssertGreaterThan(own.count, 30, "the scan found suspiciously few DesignSystem types")
        XCTAssertGreaterThan(core.count, 30, "the scan found suspiciously few Core types")
        XCTAssertTrue(own.contains("DisplayNumber"))
        XCTAssertTrue(core.contains("NumberText"))
        XCTAssertEqual(own.intersection(core).sorted(), [], "ambiguous in any file that imports Core and DesignSystem")
    }

    /// Contract A.9: no type may share its module's name.
    func testNoTypeIsNamedAfterTheModule() throws {
        XCTAssertFalse(Self.publicTopLevelTypeNames(in: try SourceFiles.all()).contains("DesignSystem"))
    }
}
