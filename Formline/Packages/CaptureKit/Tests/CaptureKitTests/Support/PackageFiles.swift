import Foundation
import XCTest

/// Reads this package's own source files so tests can scan them.
enum PackageFiles {
    struct File {
        /// Relative to the package root, e.g. "Sources/CaptureKit/Flow/CaptureFlow.swift".
        let path: String
        let contents: String

        var name: String { (path as NSString).lastPathComponent }
        var lines: [String] { contents.components(separatedBy: "\n") }
        /// The file without `//` comment lines and without the tail of lines after `//`.
        var code: String {
            lines.map { line -> String in
                guard let range = line.range(of: "//") else { return line }
                return String(line[..<range.lowerBound])
            }.joined(separator: "\n")
        }
    }

    /// The package root, found relative to this file: Tests/CaptureKitTests/Support/PackageFiles.swift.
    static func root(filePath: String = #filePath) -> URL {
        URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()   // Support
            .deletingLastPathComponent()   // CaptureKitTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // package root
    }

    /// Every `.swift` file under `Sources`, sorted by path. Skips where the checkout is not on this machine's disk.
    static func sources() throws -> [File] {
        let base = root().appendingPathComponent("Sources", isDirectory: true)
        guard FileManager.default.fileExists(atPath: root().appendingPathComponent("Package.swift").path),
              let enumerator = FileManager.default.enumerator(atPath: base.path) else {
            throw XCTSkip("The package checkout is not readable at \(root().path)")
        }
        var files: [File] = []
        for case let relative as String in enumerator where relative.hasSuffix(".swift") {
            let url = base.appendingPathComponent(relative, isDirectory: false)
            files.append(File(path: "Sources/\(relative)", contents: try String(contentsOf: url, encoding: .utf8)))
        }
        return files.sorted { $0.path < $1.path }
    }

    static func manifest() throws -> File {
        let url = root().appendingPathComponent("Package.swift", isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("The package checkout is not readable at \(root().path)")
        }
        return File(path: "Package.swift", contents: try String(contentsOf: url, encoding: .utf8))
    }
}

/// A scratch folder that is removed again when the test ends.
final class TemporaryDirectory {
    let url: URL

    init(_ name: String = "capturekit-tests") throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String) -> URL { url.appendingPathComponent(name, isDirectory: false) }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    deinit { remove() }
}
