import Core
import TestSupport
import XCTest
@testable import PoseKit

/// The committed demo clips (the simulator's "recorded" clips) through the builder and the smoother, end to end.
final class FixtureClipTests: XCTestCase {
    private func build(_ fixture: SyntheticFixtures.Fixture) async throws -> (clip: SyntheticClipFile, track: PoseTrack) {
        let clip = try SyntheticFixtures.load(fixture)
        let builder = PoseTrackBuilder(poseProvider: SyntheticPoseProvider(), footProvider: UnavailableFootKeypointProvider(),
                                       flags: .defaults, configuration: .init(source: .fixture))
        return (clip, try await builder.buildTrack(from: SyntheticClipFrameSource(clip: clip)))
    }

    func testDemoTreadmillClipBuildsIntoTheRecordedTrack() async throws {
        let (clip, track) = try await build(.demoTreadmillClip)
        XCTAssertEqual(track.frames, clip.track.frames.filter { RunnerTracker.isPerson($0) })
        XCTAssertEqual(track.frames.count, 360, "3 s at 120 fps, the runner in every frame")
        XCTAssertEqual(track.nominalFPS, 120)
        XCTAssertEqual(track.imageSize, clip.track.imageSize)
        XCTAssertEqual(track.source, .fixture)
        XCTAssertFalse(track.hasFootKeypoints)
        XCTAssertEqual(PoseSmoother().passRanges(in: track), [0..<360])
    }

    func testDemoOutdoorClipBuildsIntoTwoPasses() async throws {
        let (clip, track) = try await build(.demoOutdoorClip)
        XCTAssertEqual(track.frames, clip.track.frames.filter { RunnerTracker.isPerson($0) })
        XCTAssertEqual(track.nominalFPS, 60)
        XCTAssertFalse(track.hasFootKeypoints)
        let passes = PoseSmoother().passRanges(in: track)
        XCTAssertEqual(passes.count, 2, "out and back")
        XCTAssertTrue(passes.allSatisfy { $0.count > 100 })

        let smoothed = PoseSmoother().smooth(track)
        XCTAssertEqual(smoothed.frames.map(\.index), track.frames.map(\.index))
        XCTAssertNotEqual(smoothed, track)
        // Smoothing brings the clip closer to what really happened, if only a little at 60 fps.
        let truth = try SyntheticRunner(config: SyntheticFixtures.demoOutdoorClip.config).generate().cleanTrack
        let before = TrackComparison(track: track, reference: truth).rmsDifference
        let after = TrackComparison(track: smoothed, reference: truth).rmsDifference
        XCTAssertLessThan(after, 0.85 * before)
        // The runner fills about 0.36 of the frame height (1.75 m at 240 px/m in a 1080 px frame, joints only).
        let share = try XCTUnwrap(PoseQuality.medianShareOfFrameHeight(in: track))
        XCTAssertEqual(share, 0.36, accuracy: 0.03)
    }
}
