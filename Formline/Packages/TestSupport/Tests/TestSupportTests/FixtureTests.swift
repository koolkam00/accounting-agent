import Core
import FormlineResources
import XCTest
@testable import TestSupport

/// The synthetic clips committed under `Resources/Fixtures` must keep decoding and must keep matching what the
/// generator produces, so they cannot rot.
final class FixtureTests: XCTestCase {
    /// `Formline/Resources/Fixtures`, located from this source file.
    private var fixturesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()    // TestSupportTests
            .deletingLastPathComponent()    // Tests
            .deletingLastPathComponent()    // TestSupport
            .deletingLastPathComponent()    // Packages
            .deletingLastPathComponent()    // Formline
            .appendingPathComponent("Resources/Fixtures", isDirectory: true)
    }

    /// Generator. Run once after an intended change to the synthetic runner:
    /// `FORMLINE_WRITE_FIXTURES=1 swift test --filter FixtureTests/testWriteFixtures`
    /// It rewrites this package's fixture files and their manifest entries, and leaves other entries alone.
    func testWriteFixtures() throws {
        guard ProcessInfo.processInfo.environment["FORMLINE_WRITE_FIXTURES"] == "1" else {
            throw XCTSkip("set FORMLINE_WRITE_FIXTURES=1 to regenerate Resources/Fixtures")
        }
        let directory = fixturesDirectory
        var entries = try manifestEntries(in: directory)
        for fixture in SyntheticFixtures.all {
            let clip = try SyntheticFixtures.generate(fixture)
            let data = try clip.encoded()
            try data.write(to: directory.appendingPathComponent(fixture.fileName), options: .atomic)
            entries.removeAll { ($0["file"] as? String) == fixture.fileName }
            entries.append([
                "name": fixture.name, "file": fixture.fileName, "kind": "syntheticClip", "description": fixture.summary,
                "formatVersion": clip.formatVersion, "fps": fixture.config.fps, "frames": clip.track.frames.count,
                "generator": "TestSupport.SyntheticFixtures",
            ])
        }
        entries.sort { ($0["file"] as? String ?? "") < ($1["file"] as? String ?? "") }
        let manifest = try JSONSerialization.data(withJSONObject: ["fixtures": entries], options: [.prettyPrinted, .sortedKeys])
        try (manifest + Data("\n".utf8)).write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
    }

    private func manifestEntries(in directory: URL) throws -> [[String: Any]] {
        let url = directory.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return object?["fixtures"] as? [[String: Any]] ?? []
    }

    func testCommittedFixturesDecodeFromTheResourceBundle() throws {
        for fixture in SyntheticFixtures.all {
            let clip = try SyntheticFixtures.load(fixture)
            XCTAssertEqual(clip.formatVersion, SyntheticClipFile.currentFormatVersion, fixture.name)
            XCTAssertFalse(clip.track.frames.isEmpty, fixture.name)
            XCTAssertEqual(clip.track.source, .synthetic)
            XCTAssertEqual(clip.track.nominalFPS, fixture.config.fps)
            XCTAssertNotNil(clip.capture, fixture.name)
            XCTAssertNotNil(clip.profile, fixture.name)
            let truth = try XCTUnwrap(clip.truth, fixture.name)
            XCTAssertGreaterThanOrEqual(truth.initialContacts.count, 7, "\(fixture.name): enough steps for every MVP metric")
            for metric in MetricID.mvpSideMetrics {
                XCTAssertNotNil(truth.values[metric], "\(fixture.name): no truth for \(metric.rawValue)")
            }
            XCTAssertTrue(FormlineResources.fixtureNames().contains(fixture.name))
        }
        XCTAssertEqual(try SyntheticFixtures.load(.demoTreadmillClip).truth?.passes.count, 1)
        XCTAssertEqual(try SyntheticFixtures.load(.demoOutdoorClip).truth?.passes.map(\.nearSide), [.right, .left])
    }

    /// The committed files equal what the generator produces today. Structure and ground truth must match
    /// exactly; keypoints may differ by one rounding step, because coordinates are rounded to 0.1 px after
    /// trigonometric functions whose last bit can differ between platforms.
    func testCommittedFixturesStillEqualTheGeneratorOutput() throws {
        for fixture in SyntheticFixtures.all {
            let committed = try SyntheticFixtures.load(fixture)
            let generated = try SyntheticFixtures.generate(fixture)
            XCTAssertEqual(committed.formatVersion, generated.formatVersion)
            XCTAssertEqual(committed.capture, generated.capture, fixture.name)
            XCTAssertEqual(committed.profile, generated.profile, fixture.name)
            XCTAssertEqual(committed.track.nominalFPS, generated.track.nominalFPS)
            XCTAssertEqual(committed.track.imageSize, generated.track.imageSize)
            XCTAssertEqual(committed.track.hasFootKeypoints, generated.track.hasFootKeypoints)
            XCTAssertEqual(committed.track.frames.count, generated.track.frames.count, "\(fixture.name): regenerate with FORMLINE_WRITE_FIXTURES=1")
            for (a, b) in zip(committed.track.frames, generated.track.frames) {
                XCTAssertEqual(a.index, b.index)
                XCTAssertEqual(a.timestamp, b.timestamp, accuracy: 1e-12)
                XCTAssertEqual(Set(a.joints.keys), Set(b.joints.keys), "\(fixture.name) frame \(a.index)")
                for (joint, keypoint) in a.joints {
                    guard let other = b[joint] else { continue }
                    XCTAssertEqual(keypoint.x, other.x, accuracy: 0.1 + 1e-9, "\(fixture.name) frame \(a.index) \(joint.rawValue)")
                    XCTAssertEqual(keypoint.y, other.y, accuracy: 0.1 + 1e-9, "\(fixture.name) frame \(a.index) \(joint.rawValue)")
                    XCTAssertEqual(keypoint.confidence, other.confidence, accuracy: 0.01 + 1e-9)
                }
            }
            let truthA = try XCTUnwrap(committed.truth), truthB = try XCTUnwrap(generated.truth)
            XCTAssertEqual(truthA.passes, truthB.passes)
            XCTAssertEqual(truthA.footStrikePattern, truthB.footStrikePattern)
            XCTAssertEqual(truthA.metersPerPixel, truthB.metersPerPixel, accuracy: 1e-15)
            XCTAssertEqual(truthA.events.count, truthB.events.count)
            for (a, b) in zip(truthA.events, truthB.events) {
                XCTAssertEqual(a.kind, b.kind)
                XCTAssertEqual(a.side, b.side)
                XCTAssertEqual(a.frameIndex, b.frameIndex)
                XCTAssertEqual(a.time, b.time, accuracy: 1e-12)
            }
            XCTAssertEqual(Set(truthA.values.keys), Set(truthB.values.keys))
            for (metric, value) in truthA.values {
                XCTAssertEqual(value, truthB.values[metric] ?? .nan, accuracy: 1e-9, "\(fixture.name) \(metric.rawValue)")
            }
        }
    }

    func testManifestListsEveryFixtureFileAndTheTotalStaysSmall() throws {
        let manifest = try XCTUnwrap(try JSONSerialization.jsonObject(with: FormlineResources.fixtureData(named: "manifest")) as? [String: Any])
        let entries = try XCTUnwrap(manifest["fixtures"] as? [[String: Any]])
        let listed = Set(entries.compactMap { $0["file"] as? String })
        for fixture in SyntheticFixtures.all {
            XCTAssertTrue(listed.contains(fixture.fileName), "manifest.json must list \(fixture.fileName)")
            let entry = try XCTUnwrap(entries.first { ($0["file"] as? String) == fixture.fileName })
            XCTAssertEqual(entry["name"] as? String, fixture.name)
            XCTAssertEqual(entry["kind"] as? String, "syntheticClip")
        }
        // Budget for ALL fixture files in the bundle: 1.2 MB.
        var total = 0
        for name in FormlineResources.fixtureNames() {
            total += try FormlineResources.fixtureData(named: name).count
        }
        XCTAssertLessThan(total, 1_200_000, "Resources/Fixtures holds \(total) bytes")
    }

    func testFixtureFrameSourceReplaysTheCommittedClip() async throws {
        let source = try SyntheticFixtures.frameSource(.demoTreadmillClip)
        let description = try await source.describe()
        XCTAssertEqual(description.nominalFPS, 120)
        XCTAssertEqual(description.durationSeconds, 3)
        var count = 0
        for try await frame in source.frames() {
            XCTAssertEqual(frame.index, count)
            count += 1
        }
        XCTAssertEqual(count, 360)
    }

    func testFixtureDefinitionsAreSmallAndDistinct() {
        XCTAssertEqual(SyntheticFixtures.all.map(\.name), ["demo-treadmill-clip", "demo-outdoor-clip"])
        XCTAssertEqual(SyntheticFixtures.demoTreadmillClip.fileName, "demo-treadmill-clip.json")
        XCTAssertEqual(SyntheticFixtures.demoTreadmillClip.config.environment, .treadmill)
        XCTAssertEqual(SyntheticFixtures.demoOutdoorClip.config.environment, .outdoor)
        XCTAssertFalse(SyntheticFixtures.all.contains { $0.config.includeFootKeypoints }, "the demo clips mimic Vision: 19 joints")
        for fixture in SyntheticFixtures.all {
            XCTAssertTrue(CopySafety.isClean(fixture.summary), fixture.summary)
        }
    }
}
