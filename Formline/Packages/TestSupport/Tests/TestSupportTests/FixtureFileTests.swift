import Core
import FormlineResources
import XCTest
import TestSupport

/// The committed fixture FILES, read from `Resources/Fixtures` as plain JSON (not through the package's own
/// `Codable` types): small, valid, listed in `manifest.json`, served unchanged by the resource bundle, and
/// reproducible from their configuration.
final class FixtureFileTests: XCTestCase {
    /// `Formline/Resources/Fixtures`, located from this source file.
    private var directory: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }      // TestSupportTests, Tests, TestSupport, Packages → Formline
        return url.appendingPathComponent("Resources/Fixtures", isDirectory: true)
    }

    /// Largest single fixture this package may commit (the whole folder has a 1.2 MB budget).
    private static let largestFixtureBytes = 450_000

    private func object(_ url: URL) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], url.lastPathComponent)
    }

    private func manifestEntries() throws -> [[String: Any]] {
        let entries = try XCTUnwrap(try object(directory.appendingPathComponent("manifest.json"))["fixtures"] as? [[String: Any]])
        return entries.filter { ($0["generator"] as? String) == "TestSupport.SyntheticFixtures" }
    }

    func testManifestListsExactlyThisPackagesFixturesWithTheirFacts() throws {
        let entries = try manifestEntries()
        XCTAssertEqual(Set(entries.compactMap { $0["file"] as? String }), Set(SyntheticFixtures.all.map(\.fileName)),
                       "every synthetic clip is listed, and nothing is listed that the package no longer generates")
        XCTAssertEqual(entries.count, SyntheticFixtures.all.count, "no duplicate entries")
        for fixture in SyntheticFixtures.all {
            let entry = try XCTUnwrap(entries.first { ($0["file"] as? String) == fixture.fileName }, fixture.name)
            let url = directory.appendingPathComponent(fixture.fileName)
            let bytes = try Data(contentsOf: url)
            XCTAssertEqual(entry["name"] as? String, fixture.name)
            XCTAssertEqual(entry["kind"] as? String, "syntheticClip")
            XCTAssertEqual(entry["description"] as? String, fixture.summary)
            XCTAssertEqual(entry["formatVersion"] as? Int, 1)
            XCTAssertEqual(entry["fps"] as? Double, fixture.config.fps)
            XCTAssertLessThanOrEqual(bytes.count, Self.largestFixtureBytes, "\(fixture.fileName) is \(bytes.count) bytes")
            XCTAssertGreaterThan(bytes.count, 10_000, "\(fixture.fileName) is not a stub")
            // The bundle serves the committed bytes.
            XCTAssertEqual(try FormlineResources.fixtureData(named: fixture.name), bytes, fixture.name)
            let frames = try XCTUnwrap((try object(url)["track"] as? [String: Any])?["frames"] as? [[String: Any]])
            XCTAssertEqual(entry["frames"] as? Int, frames.count, "\(fixture.name): the manifest's frame count")
        }
    }

    func testFixtureFilesAreWellFormedClips() throws {
        let visionJoints = Set(JointName.visionJoints.map(\.rawValue))
        for fixture in SyntheticFixtures.all {
            let clip = try object(directory.appendingPathComponent(fixture.fileName))
            XCTAssertEqual(Set(clip.keys), ["formatVersion", "track", "capture", "profile", "truth"], fixture.name)
            XCTAssertEqual(clip["formatVersion"] as? Int, 1)
            let track = try XCTUnwrap(clip["track"] as? [String: Any])
            let fps = try XCTUnwrap(track["nominalFPS"] as? Double)
            XCTAssertEqual(fps, fixture.config.fps)
            XCTAssertEqual(track["source"] as? String, "synthetic")
            XCTAssertEqual(track["hasFootKeypoints"] as? Bool, false, "the demo clips mimic Vision")
            let size = try XCTUnwrap(track["imageSize"] as? [String: Double])
            let width = try XCTUnwrap(size["width"]), height = try XCTUnwrap(size["height"])
            let frames = try XCTUnwrap(track["frames"] as? [[String: Any]])
            XCTAssertGreaterThan(frames.count, 200, fixture.name)

            var previousIndex = -1
            var jointCount = 0
            for frame in frames {
                let index = try XCTUnwrap(frame["index"] as? Int)
                XCTAssertGreaterThan(index, previousIndex, "\(fixture.name): frame indices ascend")
                previousIndex = index
                XCTAssertEqual(try XCTUnwrap(frame["timestamp"] as? Double), Double(index) / fps, accuracy: 1e-12, "\(fixture.name): timestamp = index ÷ fps")
                let joints = try XCTUnwrap(frame["joints"] as? [String: [String: Double]])
                XCTAssertFalse(joints.isEmpty, "\(fixture.name): frames with nobody in view are omitted")
                XCTAssertTrue(Set(joints.keys).isSubset(of: visionJoints), "\(fixture.name) frame \(index): only Vision's 19 joints")
                for (name, keypoint) in joints {
                    let x = try XCTUnwrap(keypoint["x"]), y = try XCTUnwrap(keypoint["y"]), confidence = try XCTUnwrap(keypoint["confidence"])
                    // Noise (1.5 px, 2.25 px on the far side) is added after the in-picture test: allow 5 sigma.
                    XCTAssertTrue((-12...(width + 12)).contains(x) && (-12...(height + 12)).contains(y), "\(fixture.name) frame \(index) \(name): (\(x), \(y))")
                    XCTAssertTrue((0...1).contains(confidence), "\(fixture.name) frame \(index) \(name)")
                    XCTAssertEqual((x * 10).rounded() / 10, x, accuracy: 1e-9, "coordinates are stored to 0.1 px")
                    XCTAssertEqual((confidence * 100).rounded() / 100, confidence, accuracy: 1e-9, "confidences are stored to 0.01")
                    jointCount += 1
                }
            }
            XCTAssertGreaterThan(Double(jointCount) / Double(frames.count), 17.5, "\(fixture.name): about 1 % of joints are dropped, not more")

            let capture = try XCTUnwrap(clip["capture"] as? [String: Any])
            XCTAssertEqual(capture["environment"] as? String, fixture.config.environment.rawValue)
            XCTAssertEqual(capture["view"] as? String, "side")
            XCTAssertEqual(capture["isImported"] as? Bool, false)
            XCTAssertEqual(capture["hasMeasuredGravity"] as? Bool, true)
            XCTAssertNotNil(capture["calibration"] as? [String: Any], "\(fixture.name): the standing calibration is attached")
            let duration = try XCTUnwrap(capture["durationSeconds"] as? Double)
            XCTAssertLessThan(Double(previousIndex), duration * fps, "\(fixture.name): every frame is inside the clip")
            XCTAssertEqual(capture["treadmillBeltSpeedMetersPerSecond"] as? Double, fixture.config.environment == .treadmill ? fixture.config.speedMetersPerSecond : nil)
            XCTAssertEqual((clip["profile"] as? [String: Any])?["heightCm"] as? Double, fixture.config.runnerHeightMeters * 100)

            let truth = try XCTUnwrap(clip["truth"] as? [String: Any])
            let values = try XCTUnwrap(truth["values"] as? [String: Double])
            XCTAssertEqual(Set(values.keys), Set(MetricID.mvpSideMetrics.map(\.rawValue)), "\(fixture.name): truth for every MVP side metric, keyed by catalog id")
            XCTAssertEqual(try XCTUnwrap(values["S1"]), fixture.config.cadenceSPM, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(values["S11"]), fixture.config.speedMetersPerSecond, accuracy: 1e-9)
            let passes = try XCTUnwrap(truth["passes"] as? [[String: Any]])
            XCTAssertEqual(passes.count, fixture.config.environment == .treadmill ? 1 : 2, fixture.name)
            XCTAssertEqual(passes.first?["firstFrameIndex"] as? Int, 0)
            XCTAssertEqual(passes.last?["lastFrameIndex"] as? Int, frames.count - 1, "\(fixture.name): passes index positions in the track")
            if passes.count == 2 {
                XCTAssertNotEqual(passes[0]["direction"] as? String, passes[1]["direction"] as? String, "out and back")
                XCTAssertNotEqual(passes[0]["nearSide"] as? String, passes[1]["nearSide"] as? String)
            }
            let events = try XCTUnwrap(truth["events"] as? [[String: Any]])
            let times = try events.map { try XCTUnwrap($0["time"] as? Double) }
            XCTAssertEqual(times, times.sorted(), "\(fixture.name): events in time order")
            XCTAssertGreaterThanOrEqual(events.filter { ($0["kind"] as? String) == "initialContact" }.count, 7, "\(fixture.name): at least 6 steps for S1")
            for event in events {
                let index = try XCTUnwrap(event["frameIndex"] as? Int)
                XCTAssertTrue(frames.indices.contains(index), "\(fixture.name): event frame index \(index)")
                let frameTime = try XCTUnwrap(frames[index]["timestamp"] as? Double), time = try XCTUnwrap(event["time"] as? Double)
                XCTAssertLessThan(abs(frameTime - time), 2.5 / fps, "\(fixture.name): an event sits at a nearby frame")
            }
        }
    }

    /// Reproducible: the committed file is in the encoder's canonical form (decode → encode gives the same bytes)
    /// and equals what the generator writes today. Byte equality is asserted where the fixtures are generated
    /// (Linux); on Apple platforms libm's last bit may differ, and `FixtureTests` compares within one rounding step.
    func testCommittedFixturesAreExactlyTheGeneratorOutputOnLinux() throws {
        #if os(Linux)
        for fixture in SyntheticFixtures.all {
            let committed = try Data(contentsOf: directory.appendingPathComponent(fixture.fileName))
            XCTAssertEqual(try SyntheticClipFile.decode(committed).encoded(), committed, "\(fixture.fileName) is not in canonical form")
            let generated = try SyntheticFixtures.generate(fixture).encoded()
            XCTAssertEqual(generated, committed,
                           "\(fixture.fileName) differs from the generator: regenerate with FORMLINE_WRITE_FIXTURES=1 swift test --filter FixtureTests/testWriteFixtures")
            XCTAssertEqual(try SyntheticFixtures.generate(fixture).encoded(), generated, "generation is deterministic")
        }
        #else
        throw XCTSkip("byte-for-byte comparison runs where the fixtures are generated (Linux)")
        #endif
    }
}
