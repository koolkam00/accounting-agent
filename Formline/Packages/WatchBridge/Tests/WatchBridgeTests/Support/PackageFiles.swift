import Foundation
import XCTest

/// Reads this package's own files so tests can scan them.
/// Skips, rather than fails, only where the checkout is not on the test machine's disk at all.
enum PackageFiles {
    struct File {
        /// Relative to the package root, e.g. "Sources/WatchBridge/Messages/WatchMessage.swift".
        let path: String
        let contents: String

        /// Lines that are not `//` comments, with any trailing `//` comment cut off.
        var codeLines: [String] {
            contents.components(separatedBy: "\n").compactMap { line in
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { return nil }
                guard let comment = line.range(of: "//") else { return line }
                return String(line[..<comment.lowerBound])
            }
        }

        var code: String { codeLines.joined(separator: "\n") }
    }

    /// The package root, found relative to this file: Tests/WatchBridgeTests/Support/PackageFiles.swift.
    /// (`#filePath` is written in the body on purpose: as a default argument it would be the caller's file,
    /// and a caller one folder up would get the wrong root.)
    static func root() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Support
            .deletingLastPathComponent()   // WatchBridgeTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // package root
    }

    static func manifest() throws -> File {
        let url = root().appendingPathComponent("Package.swift", isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("The package checkout is not readable at \(root().path)")
        }
        return File(path: "Package.swift", contents: try read(url))
    }

    /// Every `.swift` file under a top-level folder of the package ("Sources" or "Tests"), sorted by path.
    static func swiftFiles(under folder: String) throws -> [File] {
        _ = try manifest()
        let base = root().appendingPathComponent(folder, isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(atPath: base.path) else {
            XCTFail("\(folder) is missing from the package at \(root().path)")
            return []
        }
        var files: [File] = []
        for case let relative as String in enumerator where relative.hasSuffix(".swift") {
            let url = base.appendingPathComponent(relative, isDirectory: false)
            files.append(File(path: "\(folder)/\(relative)", contents: try read(url)))
        }
        return files.sorted { $0.path < $1.path }
    }

    static func file(_ path: String) throws -> File {
        _ = try manifest()
        return File(path: path, contents: try read(root().appendingPathComponent(path, isDirectory: false)))
    }

    /// Reads a local file through a file handle.
    private static func read(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.readToEnd() ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
