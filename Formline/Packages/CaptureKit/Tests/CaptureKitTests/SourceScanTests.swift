import Core
import Foundation
import XCTest
@testable import CaptureKit

/// Text scans of this package's own sources for the hard constraints (spec §1, contract A.11).
///
/// Every banned symbol below is spelled in pieces, so this file passes its own scan and any repo-wide one.
final class SourceScanTests: XCTestCase {
    private func joined(_ pieces: [[String]]) -> [String] { pieces.map { $0.joined() } }

    private var adapterFiles: [String] {
        ["CameraSession.swift", "CameraSession+Conditions.swift", "CameraFrameSource.swift", "CameraPreviewLayerProviding.swift",
         "MovieClipRecorder.swift", "MovieFrameSource.swift", "CoreMotionSource.swift", "SpeechSynthesizerGuide.swift"]
    }

    /// The scans are not empty-handed: they read the files that matter.
    func testTheScanSeesThePackage() throws {
        let sources = try PackageFiles.sources()
        XCTAssertGreaterThanOrEqual(sources.count, 55)
        for name in adapterFiles + ["CaptureFlow.swift", "CaptureCoordinator.swift", "LiveCheckEvaluator.swift", "GuidanceScript.swift"] {
            XCTAssertEqual(sources.filter { $0.name == name }.count, 1, "\(name) was not scanned")
        }
        for file in sources { XCTAssertFalse(file.contents.isEmpty, file.path) }
    }

    // MARK: No audio capture

    /// Hard constraint: "No audio capture. Never add an audio input to the capture session, and never request
    /// microphone permission." Task: "a source scan test proving the package never mentions an audio capture
    /// device, an audio input, or the microphone." Whole files are scanned, comments included, ignoring case.
    func testNoSourceMentionsAnAudioCaptureDeviceAnAudioInputOrTheMicrophone() throws {
        let banned = joined([
            ["micro", "phone"], ["Micro", "phone", "Usage"], ["builtIn", "Mic"],
            ["AVCapture", "Audio"], ["AVAudio", "Session"], ["AVAudio", "Recorder"], ["AVAudio", "Engine"], ["AVAudio", "Application"],
            ["AVAudio", "InputNode"], ["input", "Node"], ["record", "Permission"], ["SF", "Speech"], ["import ", "Speech"],
            ["MediaType", ".audio"], ["MediaType", "Audio"], ["audio", " input"], ["audio", "Input"], ["audio", " device"], ["audio", "Device"],
            ["audio", " capture"], ["Audio", "Queue"], ["Audio", "Unit"], ["audio", "Settings"], ["play", "AndRecord"],
        ])
        // The audio media type written the short way: ".audio" not followed by more letters.
        let shortMediaType = try NSRegularExpression(pattern: "\\." + "audio" + "\\b", options: [.caseInsensitive])
        for file in try PackageFiles.sources() {
            for symbol in banned {
                XCTAssertNil(file.contents.range(of: symbol, options: .caseInsensitive), "\(file.path) mentions \(symbol)")
            }
            let range = NSRange(file.contents.startIndex..<file.contents.endIndex, in: file.contents)
            XCTAssertEqual(shortMediaType.numberOfMatches(in: file.contents, options: [], range: range), 0, "\(file.path) uses the audio media type")
        }
    }

    /// The only places the word appears at all: the pure "never pick a format that needs audio" rule, and the
    /// speech synthesizer's output routing switch.
    func testTheWordAudioOnlyAppearsInTheFormatRuleAndTheSpeechOutputSwitch() throws {
        let word = ["au", "dio"].joined()
        let allowed: [String: [String]] = [
            "CaptureFormatDescriptor.swift": ["requiresAudio"],
            "FormatSelector.swift": ["requiresAudio", "never one that needs audio"],
            "CameraSession.swift": ["requiresAudio: false"],
            "SpeechSynthesizerGuide.swift": ["usesApplicationAudioSession"],
        ]
        for file in try PackageFiles.sources() {
            for line in file.lines where line.range(of: word, options: .caseInsensitive) != nil {
                let permitted = allowed[file.name] ?? []
                XCTAssertTrue(permitted.contains { line.contains($0) }, "\(file.path): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }

    /// The capture session is video only: one camera input, one video output, and every media type named anywhere
    /// in the package is `.video`.
    func testTheCaptureSessionHasOneVideoInputOneVideoOutputAndNothingElse() throws {
        let sources = try PackageFiles.sources()
        let session = try XCTUnwrap(sources.first { $0.name == "CameraSession.swift" }).code
        XCTAssertEqual(session.components(separatedBy: ".addInput(").count - 1, 1)
        XCTAssertEqual(session.components(separatedBy: ".addOutput(").count - 1, 1)
        XCTAssertEqual(session.components(separatedBy: "AVCaptureDeviceInput(").count - 1, 1)
        XCTAssertTrue(session.contains("AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)"), "the back wide camera")
        XCTAssertTrue(session.contains("AVCaptureVideoDataOutput()"))
        XCTAssertFalse(session.contains("AVCaptureMovieFileOutput"), "a movie file output would bring its own sound connection")

        let mediaType = try NSRegularExpression(pattern: #"(?:for|mediaType|withMediaType|with):\s*\.([A-Za-z]+)"#)
        var named: [String] = []
        for file in sources where file.path.contains("/Adapters/") {
            let code = file.code
            for match in mediaType.matches(in: code, options: [], range: NSRange(code.startIndex..<code.endIndex, in: code)) {
                if let range = Range(match.range(at: 1), in: code) { named.append(String(code[range])) }
            }
        }
        XCTAssertGreaterThanOrEqual(named.count, 8, "authorisation, camera, connection, writer input, reader tracks")
        XCTAssertEqual(Set(named), ["video"])

        let recorder = try XCTUnwrap(sources.first { $0.name == "MovieClipRecorder.swift" }).code
        XCTAssertEqual(recorder.components(separatedBy: "AVAssetWriterInput(").count - 1, 1, "a video input only")
        XCTAssertEqual(recorder.components(separatedBy: ".add(").count - 1, 1)
        // The speech synthesizer is used for output only.
        let speech = try XCTUnwrap(sources.first { $0.name == "SpeechSynthesizerGuide.swift" }).code
        XCTAssertTrue(speech.contains("AVSpeechSynthesizer()"))
        XCTAssertFalse(speech.contains("Recogni"))
    }

    // MARK: Platform gates and imports

    /// Contract A.7: adapters over AVFoundation and CoreMotion are whole files inside `#if os(iOS)`.
    func testEveryAdapterIsAWholeFileInsideThePlatformGate() throws {
        let adapters = try PackageFiles.sources().filter { $0.path.contains("/Adapters/") }
        XCTAssertEqual(Set(adapters.map(\.name)), Set(adapterFiles))
        for file in adapters {
            let lines = file.lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            XCTAssertEqual(lines.first, "#if os(iOS)", file.path)
            XCTAssertEqual(lines.last, "#endif", file.path)
            XCTAssertEqual(file.contents.components(separatedBy: "#if ").count - 1, 1, "\(file.path): one gate, around everything")
        }
    }

    /// Everything outside `Adapters/` is pure: Core and Foundation only, so it builds and is tested on Linux.
    /// Contract B2: the library depends on Core only.
    func testPureSourcesImportOnlyCoreAndFoundation() throws {
        let importLine = try NSRegularExpression(pattern: #"^\s*(?:@[A-Za-z_]+\s+)*import\s+(?:(?:class|struct|enum|protocol|func|var|let|typealias)\s+)?([A-Za-z_][A-Za-z0-9_]*)"#,
                                                 options: [.anchorsMatchLines])
        func imports(of file: PackageFiles.File) -> Set<String> {
            let text = file.contents
            return Set(importLine.matches(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text)).compactMap {
                Range($0.range(at: 1), in: text).map { String(text[$0]) }
            })
        }
        var adapterImports = Set<String>()
        for file in try PackageFiles.sources() {
            if file.path.contains("/Adapters/") {
                adapterImports.formUnion(imports(of: file))
            } else {
                XCTAssertTrue(imports(of: file).isSubset(of: ["Core", "Foundation"]), "\(file.path) imports \(imports(of: file).sorted())")
            }
        }
        XCTAssertEqual(adapterImports, ["AVFoundation", "Core", "CoreImage", "CoreMedia", "CoreMotion", "CoreVideo", "Foundation", "ImageIO"])
        let manifest = try PackageFiles.manifest().contents
        XCTAssertTrue(manifest.contains(#".target(name: "CaptureKit", dependencies: [.product(name: "Core", package: "Core")])"#),
                      "the library target depends on Core only; TestSupport is for the tests")
    }

    // MARK: No network, no store, nothing unsafe

    /// Hard constraint: "No network calls during capture or analysis."
    func testNoSourceTouchesTheNetwork() throws {
        let banned = joined([
            ["URL", "Session"], ["URL", "Request"], ["NW", "Connection"], ["NW", "Listener"], ["import ", "Network"], ["CF", "Network"],
            ["ht", "tp:"], ["ht", "tps:"], ["Web", "Socket"], ["Web", "Kit"], ["Multipeer"], ["Cloud", "Kit"], ["get", "addrinfo"],
        ])
        for file in try PackageFiles.sources() {
            for symbol in banned {
                XCTAssertNil(file.contents.range(of: symbol, options: .caseInsensitive), "\(file.path) mentions \(symbol)")
            }
        }
    }

    /// Hard constraint: "The paywall never appears … during capture." Nothing in the capture package knows a
    /// store exists.
    func testNoSourceKnowsAboutThePaywall() throws {
        let banned = joined([["pay", "wall"], ["Store", "Kit"], ["Entitle", "ment"], ["purch", "ase"], ["subscri", "ption"], ["import ", "Entitlements"]])
        for file in try PackageFiles.sources() {
            for symbol in banned {
                XCTAssertNil(file.contents.range(of: symbol, options: .caseInsensitive), "\(file.path) mentions \(symbol)")
            }
        }
    }

    /// Contract A.5: no force unwraps or traps in production paths, no unsafe opt-outs, no global mutable state.
    func testNoUnsafeShortcuts() throws {
        let banned = ["try!", "fatalError(", "preconditionFailure(", "as!", "nonisolated(unsafe)", "@preconcurrency", "static var shared", "static let shared",
                      "Date()", "Thread.sleep", "Task.sleep"]
        let forceUnwrap = try NSRegularExpression(pattern: #"[A-Za-z0-9_\)\]]!(?:\.|\s|\)|,|$)"#, options: [.anchorsMatchLines])
        for file in try PackageFiles.sources() {
            let code = file.code
            for symbol in banned where !(symbol == "Date()" && file.name == "DateProviding.swift") {
                XCTAssertFalse(code.contains(symbol), "\(file.path) uses \(symbol)")
            }
            let matches = forceUnwrap.matches(in: code, options: [], range: NSRange(code.startIndex..<code.endIndex, in: code))
            // `[String: Any]!` is the SDK's own declaration style, not a force unwrap; nothing here declares one.
            XCTAssertEqual(matches.count, 0, "\(file.path) force-unwraps")
        }
    }

    /// Contract A.5: "`@unchecked Sendable` only for a lock-protected class, with a comment saying what protects it."
    func testEveryUncheckedSendableSaysWhatProtectsIt() throws {
        var count = 0
        for file in try PackageFiles.sources() where file.contents.contains("@unchecked Sendable") {
            count += file.contents.components(separatedBy: ": @unchecked Sendable").count - 1
                + file.contents.components(separatedBy: ", @unchecked Sendable").count - 1
            XCTAssertTrue(file.contents.contains("// @unchecked Sendable:"), "\(file.path) does not say what protects its state")
            XCTAssertTrue(file.contents.contains("NSLock()"), "\(file.path) has no lock")
            XCTAssertTrue(file.path.contains("/Adapters/"), "\(file.path): pure code needs no unchecked conformance")
        }
        XCTAssertEqual(count, 5, "CameraSession, CameraFrameSource, MovieClipRecorder, MovieFrameReader, CoreMotionSource")
    }

    /// Contract A.10: small units. No source file is longer than about 300 lines.
    func testSourceFilesStaySmall() throws {
        for file in try PackageFiles.sources() {
            XCTAssertLessThanOrEqual(file.lines.count, 300, file.path)
        }
    }
}

/// How a movie's display matrix maps to the turn that makes its frames upright.
final class MovieOrientationTests: XCTestCase {
    /// A portrait clip from the back camera carries (0, 1, −1, 0): a point (x, y) is shown at (−y, x), so the
    /// x-axis goes to +y — clockwise in a y-down frame.
    func testTheFourRotations() {
        XCTAssertEqual(MovieOrientation(a: 1, b: 0, c: 0, d: 1), .upright)
        XCTAssertEqual(MovieOrientation(a: 0, b: 1, c: -1, d: 0), .quarterTurnClockwise)
        XCTAssertEqual(MovieOrientation(a: -1, b: 0, c: 0, d: -1), .halfTurn)
        XCTAssertEqual(MovieOrientation(a: 0, b: -1, c: 1, d: 0), .quarterTurnCounterClockwise)
        // Check the direction from first principles: where does the stored x-axis end up on screen?
        func shown(_ x: Double, _ y: Double, a: Double, b: Double, c: Double, d: Double) -> (Double, Double) { (a * x + c * y, b * x + d * y) }
        let axis = shown(1, 0, a: 0, b: 1, c: -1, d: 0)
        XCTAssertEqual(axis.0, 0)
        XCTAssertEqual(axis.1, 1, "+x is shown pointing down the screen: a quarter turn clockwise")
    }

    func testRoundingAndAnythingElseIsUpright() {
        XCTAssertEqual(MovieOrientation(a: 1e-9, b: 0.999_999, c: -1.000_001, d: 0), .quarterTurnClockwise)
        XCTAssertEqual(MovieOrientation(a: -1, b: 0, c: 0, d: 1), .upright, "a mirrored track is not turned")
        XCTAssertEqual(MovieOrientation(a: 0.7, b: 0.7, c: -0.7, d: 0.7), .upright, "nor is a skewed one")
        XCTAssertEqual(MovieOrientation.allCases.map(\.rawValue), [0, 1, 2, 3])
    }

    func testUprightSizeSwapsForQuarterTurns() {
        let stored = PixelSize(width: 1920, height: 1080)
        XCTAssertEqual(MovieOrientation.upright.uprightSize(forStored: stored), stored)
        XCTAssertEqual(MovieOrientation.halfTurn.uprightSize(forStored: stored), stored)
        XCTAssertEqual(MovieOrientation.quarterTurnClockwise.uprightSize(forStored: stored), PixelSize(width: 1080, height: 1920))
        XCTAssertEqual(MovieOrientation.quarterTurnCounterClockwise.uprightSize(forStored: stored), PixelSize(width: 1080, height: 1920))
    }
}
