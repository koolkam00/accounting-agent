import Core
import XCTest
@testable import TestSupport

/// The simulator's "recorded clip": a JSON pose track with a format version, and the source that replays it.
final class SyntheticClipFileTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("formline-testsupport-\(Samples.uuid(seed: 99).uuidString)-\(name.hashValue.magnitude)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testClipRoundTripsThroughDataWithEverythingAttached() throws {
        let run = try Runs.generate(Runs.short(.noisy, seconds: 0.5, fps: 60))
        let clip = SyntheticClipFile(run: run)
        XCTAssertEqual(clip.formatVersion, 1)
        XCTAssertEqual(SyntheticClipFile.currentFormatVersion, 1)
        let decoded = try SyntheticClipFile.decode(clip.encoded())
        XCTAssertEqual(decoded, clip)
        XCTAssertEqual(decoded.track, run.track)
        XCTAssertEqual(decoded.capture, run.capture)
        XCTAssertEqual(decoded.profile, run.profile)
        XCTAssertEqual(decoded.truth, run.truth)
    }

    func testClipRoundTripsThroughAFileWithTheClipExtension() throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.25, fps: 60))
        let clip = SyntheticClipFile(track: run.track, capture: run.capture)
        let url = try temporaryDirectory().appendingPathComponent("run-1." + SyntheticClipFile.fileExtension)
        XCTAssertEqual(url.lastPathComponent, "run-1.formlineclip.json")
        XCTAssertTrue(SyntheticClipFile.isClipFileName(url.lastPathComponent))
        XCTAssertFalse(SyntheticClipFile.isClipFileName("run-1.json"))
        try clip.write(to: url)
        XCTAssertEqual(try SyntheticClipFile.read(from: url), clip)
        XCTAssertNil(try SyntheticClipFile.read(from: url).truth)
        XCTAssertThrowsError(try SyntheticClipFile.read(from: url.deletingLastPathComponent().appendingPathComponent("missing.formlineclip.json")))
    }

    /// The documented JSON shape, so a recorder that only knows Core can write clips.
    func testEncodedClipIsTheDocumentedJSONObject() throws {
        let track = PoseTrack(frames: [PoseFrame(index: 3, timestamp: 0.05, joints: [.nose: Keypoint(x: 1.5, y: 2.5, confidence: 0.75)])],
                              nominalFPS: 60, imageSize: PixelSize(width: 640, height: 480), hasFootKeypoints: false, source: .synthetic)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: SyntheticClipFile(track: track).encoded()) as? [String: Any])
        XCTAssertEqual(json["formatVersion"] as? Int, 1)
        XCTAssertEqual(Set(json.keys), ["formatVersion", "track"], "optional parts are omitted when absent")
        let encodedTrack = try XCTUnwrap(json["track"] as? [String: Any])
        XCTAssertEqual(encodedTrack["nominalFPS"] as? Double, 60)
        XCTAssertEqual(encodedTrack["source"] as? String, "synthetic")
        let frame = try XCTUnwrap((encodedTrack["frames"] as? [[String: Any]])?.first)
        XCTAssertEqual(frame["index"] as? Int, 3)
        let nose = try XCTUnwrap((frame["joints"] as? [String: [String: Double]])?["nose"], "joints are keyed by joint name")
        XCTAssertEqual(nose, ["x": 1.5, "y": 2.5, "confidence": 0.75])
        // Deterministic output: sorted keys, so equal clips encode to equal bytes.
        XCTAssertEqual(try SyntheticClipFile(track: track).encoded(), try SyntheticClipFile(track: track).encoded())
    }

    func testABarePoseTrackIsAcceptedAsVersionZero() throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.1, fps: 60))
        let bare = try JSONEncoder().encode(run.track)
        let clip = try SyntheticClipFile.decode(bare)
        XCTAssertEqual(clip.formatVersion, 0)
        XCTAssertEqual(clip.track, run.track)
        XCTAssertNil(clip.capture)
    }

    func testNewerVersionsAndForeignJSONAreRejected() throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.1, fps: 60))
        var newer = SyntheticClipFile(track: run.track)
        newer.formatVersion = 2
        XCTAssertThrowsError(try SyntheticClipFile.decode(newer.encoded())) {
            XCTAssertEqual($0 as? SyntheticClipFile.ClipError, .unsupportedFormatVersion(2))
        }
        // A future file whose track no longer decodes is still reported as "too new", not as garbage.
        XCTAssertThrowsError(try SyntheticClipFile.decode(Data(#"{"formatVersion": 7, "track": {"shape": "new"}}"#.utf8))) {
            XCTAssertEqual($0 as? SyntheticClipFile.ClipError, .unsupportedFormatVersion(7))
        }
        for garbage in [#"{"hello": "world"}"#, "[]", "not json", ""] {
            XCTAssertThrowsError(try SyntheticClipFile.decode(Data(garbage.utf8)), garbage) {
                XCTAssertEqual($0 as? SyntheticClipFile.ClipError, .notAClip)
            }
        }
    }

    func testRoundingKeepsStructureAndShrinksTheFile() throws {
        let run = try Runs.generate(Runs.short(.noisy, seconds: 0.5, fps: 60))
        let full = SyntheticClipFile(run: run)
        let rounded = SyntheticClipFile(run: run, coordinateDecimals: 1)
        XCTAssertEqual(rounded, full.rounded(coordinateDecimals: 1, confidenceDecimals: 2))
        XCTAssertEqual(rounded.track.frames.count, full.track.frames.count)
        XCTAssertEqual(rounded.truth, full.truth, "ground truth is not rounded")
        for (a, b) in zip(rounded.track.frames, full.track.frames) {
            XCTAssertEqual(a.index, b.index)
            XCTAssertEqual(a.timestamp, b.timestamp)
            XCTAssertEqual(Set(a.joints.keys), Set(b.joints.keys))
            for (joint, keypoint) in a.joints {
                let original = try XCTUnwrap(b[joint])
                XCTAssertEqual(keypoint.x, original.x, accuracy: 0.05 + 1e-9)
                XCTAssertEqual(keypoint.y, original.y, accuracy: 0.05 + 1e-9)
                XCTAssertEqual(keypoint.confidence, original.confidence, accuracy: 0.005 + 1e-9)
                XCTAssertEqual((keypoint.x * 10).rounded(), keypoint.x * 10, accuracy: 1e-6, "0.1 px grid")
            }
        }
        XCTAssertLessThan(Double(try rounded.encoded().count), 0.7 * Double(try full.encoded().count), "rounding removes at least 30 % of the bytes")
    }

    func testClipFrameSourceReplaysTheClipIncludingFramesWithNobodyInView() async throws {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = 30
        let run = try Runs.generate(config)
        let clip = SyntheticClipFile(run: run)
        let source = try SyntheticClipFrameSource(data: clip.encoded())
        XCTAssertEqual(source.totalFrameCount, config.frameCount)
        let description = try await source.describe()
        XCTAssertEqual(description, FrameSourceDescription(nominalFPS: 30, size: config.imageSize, durationSeconds: config.durationSeconds, isLive: false))
        var poses: [PoseFrame] = []
        var indices: [Int] = []
        for try await frame in source.frames() {
            indices.append(frame.index)
            if case .syntheticPose(let pose) = frame.payload, !pose.joints.isEmpty { poses.append(pose) }
        }
        XCTAssertEqual(indices, Array(0..<config.frameCount))
        XCTAssertEqual(poses, run.track.frames)

        // A clip without capture metadata ends at its last recorded frame.
        let bare = SyntheticClipFrameSource(clip: SyntheticClipFile(track: run.track))
        XCTAssertEqual(bare.totalFrameCount, (run.track.frames.last?.index ?? 0) + 1)
        let bareDescription = try await bare.describe()
        XCTAssertEqual(bareDescription.durationSeconds ?? 0, Double(bare.totalFrameCount) / 30, accuracy: 1e-9)
    }

    /// The replayed clip goes through the provider doubles exactly like a generated run.
    func testReplayedClipFeedsThePoseProvider() async throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.2, fps: 60))
        let url = try temporaryDirectory().appendingPathComponent("clip.formlineclip.json")
        try SyntheticClipFile(run: run).write(to: url)
        let source = try SyntheticClipFrameSource(url: url)
        let provider = SyntheticPoseProvider()
        var count = 0
        for try await frame in source.frames() {
            let people = try await provider.poses(in: frame)
            XCTAssertEqual(people.count, 1)
            XCTAssertEqual(people.first?[.rightKnee], run.track.frames[count][.rightKnee])
            count += 1
        }
        XCTAssertEqual(count, 12)
    }
}
