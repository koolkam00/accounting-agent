import Foundation
import XCTest

/// Reads this package's own sources so tests can lint them (copy rules, no fixed font sizes, …).
/// Skips, rather than fails, where the checkout is not on the test machine's disk.
enum SourceFiles {
    struct File {
        let relativePath: String
        let contents: String

        var lines: [String] { contents.components(separatedBy: "\n") }

        /// Lines with `//` comments removed, so prose in comments is not linted as code or copy.
        var codeLines: [String] {
            lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        }

        var code: String { codeLines.joined(separator: "\n") }

        /// Contents of every single-line string literal in the file's code.
        var stringLiterals: [String] {
            guard let regex = try? NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#) else { return [] }
            return codeLines.flatMap { line -> [String] in
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                return regex.matches(in: line, range: range).compactMap { match in
                    Range(match.range(at: 1), in: line).map { String(line[$0]) }
                }
            }
        }
    }

    /// `Sources/DesignSystem`, found relative to this test file.
    static func sourcesDirectory(filePath: String = #filePath) -> URL {
        URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()   // DesignSystemTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // package root
            .appendingPathComponent("Sources/DesignSystem", isDirectory: true)
    }

    static func all() throws -> [File] {
        try files(under: sourcesDirectory(), marker: "/Sources/DesignSystem/")
    }

    /// The sources of a sibling package (`../<Name>/Sources/<Name>`), e.g. Core.
    static func sibling(package name: String, filePath: String = #filePath) throws -> [File] {
        let root = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()   // DesignSystemTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // package root
            .deletingLastPathComponent()   // Packages
            .appendingPathComponent("\(name)/Sources/\(name)", isDirectory: true)
        return try files(under: root, marker: "/Sources/\(name)/")
    }

    private static func files(under root: URL, marker: String) throws -> [File] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            throw XCTSkip("Package sources are not readable at \(root.path)")
        }
        var files: [File] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let contents = try String(contentsOf: url, encoding: .utf8)
            // Everything after the last ".../Sources/<Module>/", whatever the checkout's prefix looks like.
            let path = url.path
            let relative = path.range(of: marker, options: .backwards)
                .map { String(path[$0.upperBound...]) } ?? url.lastPathComponent
            files.append(File(relativePath: relative, contents: contents))
        }
        guard !files.isEmpty else {
            throw XCTSkip("Package sources are not readable at \(root.path)")
        }
        return files.sorted { $0.relativePath < $1.relativePath }
    }

    /// Files under `SwiftUI/`.
    static func swiftUI() throws -> [File] {
        try all().filter { $0.relativePath.hasPrefix("SwiftUI/") }
    }

    /// Files under `SwiftUI/Components/`: one per component.
    static func components() throws -> [File] {
        try all().filter { $0.relativePath.hasPrefix("SwiftUI/Components/") }
    }

    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return ["<bad pattern \(pattern)>"] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }
}
