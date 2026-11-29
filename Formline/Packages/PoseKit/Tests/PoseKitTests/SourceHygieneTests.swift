import Foundation
import XCTest

/// Rules that the Linux compiler cannot check for this package, checked on the source text instead:
/// the Apple-framework adapters are never compiled here, so their gating and their promises are read from the files.
final class SourceHygieneTests: XCTestCase {
    private var sourcesDirectory: URL {
        URL(fileURLWithPath: #filePath)                 // …/PoseKit/Tests/PoseKitTests/SourceHygieneTests.swift
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PoseKit")
    }

    private func sourceFiles() throws -> [(name: String, text: String)] {
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: sourcesDirectory, includingPropertiesForKeys: nil))
        var files: [(name: String, text: String)] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
        }
        return files.sorted { $0.name < $1.name }
    }

    private static let appleFrameworks = ["Vision", "CoreML", "CoreVideo", "CoreGraphics", "ImageIO", "AVFoundation", "UIKit", "CoreImage", "Accelerate"]

    /// Contract A.7: adapters over Vision and Core ML are whole files inside `#if os(iOS)` … `#endif`, and nothing
    /// else imports an Apple-only framework (so the logic builds and is tested on Linux).
    func testAppleFrameworkImportsOnlyAppearInFilesThatAreEntirelyIOSOnly() throws {
        let files = try sourceFiles()
        XCTAssertGreaterThan(files.count, 12)
        var gated: [String] = []
        for file in files {
            let lines = file.text.split(separator: "\n", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
            let imports = lines.filter { $0.hasPrefix("import ") }.map { String($0.dropFirst("import ".count)) }
            let usesAppleFramework = imports.contains { Self.appleFrameworks.contains($0) }
            let isWholeFileGated = lines.first == "#if os(iOS)" && lines.last == "#endif"
                && lines.filter { $0.hasPrefix("#if") }.count == 1 && lines.filter { $0.hasPrefix("#endif") }.count == 1
            if usesAppleFramework {
                XCTAssertTrue(isWholeFileGated, "\(file.name) imports an Apple framework but is not wholly inside #if os(iOS)")
                gated.append(file.name)
            }
            XCTAssertTrue(imports.allSatisfy { ["Core", "Foundation"].contains($0) || Self.appleFrameworks.contains($0) },
                          "\(file.name) imports something outside Core, Foundation and the gated Apple frameworks: \(imports)")
        }
        XCTAssertEqual(gated, ["CoreMLFootKeypointProvider.swift", "VisionPoseProvider.swift"])
    }

    /// Spec §1 "On-device processing only": no networking API anywhere in the package, and no audio capture.
    func testNoNetworkingOrAudioCaptureAPIIsReferenced() throws {
        let banned = ["URLSession", "URLRequest", "NWConnection", "import Network", "CFSocket", "URLProtocol", "import CloudKit",
                      "AVAudio", "AVCaptureAudio", "icrophone", "http://", "https://"]
        for file in try sourceFiles() {
            for token in banned {
                XCTAssertFalse(file.text.contains(token), "\(file.name) mentions \(token)")
            }
        }
    }

    /// The adapters say in so many words that they run on the device.
    func testAdaptersStateThatTheyRunOnDevice() throws {
        let files = Dictionary(uniqueKeysWithValues: try sourceFiles().map { ($0.name, $0.text) })
        XCTAssertTrue(try XCTUnwrap(files["VisionPoseProvider.swift"]).contains("Vision runs on this device"))
        XCTAssertTrue(try XCTUnwrap(files["VisionPoseProvider.swift"]).contains("VNDetectHumanBodyPoseRequest"))
        XCTAssertTrue(try XCTUnwrap(files["VisionPoseProvider.swift"]).contains("\"vision-body-2d\""))
        XCTAssertTrue(try XCTUnwrap(files["CoreMLFootKeypointProvider.swift"]).contains("Core ML runs on this device"))
    }

    /// Hard constraint: no identifier or text about the foot's roll (spec §4.4) and no type named after the module.
    func testNoForbiddenIdentifiers() throws {
        for file in try sourceFiles() {
            let lowered = file.text.lowercased()
            for token in ["pronat", "rearfoot", "supinat"] {
                XCTAssertFalse(lowered.contains(token), "\(file.name) mentions \(token)")
            }
            for declaration in ["struct PoseKit ", "enum PoseKit ", "class PoseKit ", "struct PoseKit:", "enum PoseKit:", "class PoseKit:"] {
                XCTAssertFalse(file.text.contains(declaration), "\(file.name) declares a type named after the module")
            }
        }
    }
}
