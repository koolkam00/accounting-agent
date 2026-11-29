import Core
import TestSupport
import XCTest
@testable import PoseKit

/// What smoothing must leave alone, and where it must stop: frame bookkeeping, missing joints, passes.
final class PoseSmootherTests: XCTestCase {
    private func noisyRun(_ environment: CaptureEnvironment, fps: Double = 120) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.noisy
        config.environment = environment
        config.fps = fps
        config.durationSeconds = 8
        config.passCount = 2
        return try SyntheticRunner(config: config).generate()
    }

    private func track(_ frames: [PoseFrame], like other: PoseTrack) -> PoseTrack {
        PoseTrack(frames: frames, nominalFPS: other.nominalFPS, imageSize: other.imageSize, hasFootKeypoints: other.hasFootKeypoints, source: other.source)
    }

    // MARK: 1:1 bookkeeping

    /// "preserving frame count and indices 1:1 … joints absent in a frame stay absent; confidences untouched" —
    /// on clips with 2.5 px jitter, jittering confidences, 2 % of joints and 1 % of frames missing.
    func testFrameCountIndicesTimestampsJointSetsAndConfidencesArePreserved() throws {
        for environment in CaptureEnvironment.allCases {
            for fps in [30.0, 60, 120, 240] {
                let raw = try noisyRun(environment, fps: fps).track
                let smoothed = PoseSmoother().smooth(raw)
                let label = "\(environment), \(fps) fps"
                XCTAssertEqual(smoothed.frames.count, raw.frames.count, label)
                XCTAssertEqual(smoothed.frames.map(\.index), raw.frames.map(\.index), label)
                XCTAssertEqual(smoothed.frames.map(\.timestamp), raw.frames.map(\.timestamp), label)
                XCTAssertEqual(smoothed.nominalFPS, raw.nominalFPS)
                XCTAssertEqual(smoothed.imageSize, raw.imageSize)
                XCTAssertEqual(smoothed.hasFootKeypoints, raw.hasFootKeypoints)
                XCTAssertEqual(smoothed.source, raw.source)
                var missing = 0
                var moved = 0
                for (after, before) in zip(smoothed.frames, raw.frames) {
                    XCTAssertEqual(Set(after.joints.keys), Set(before.joints.keys), label + ", frame \(before.index)")
                    XCTAssertEqual(after.joints.mapValues(\.confidence), before.joints.mapValues(\.confidence), label + ", frame \(before.index)")
                    missing += JointName.allCases.count - before.joints.count
                    moved += after.joints.filter { $0.value != before.joints[$0.key] }.count
                }
                XCTAssertGreaterThan(missing, 20, label + ": the clip really has missing joints")
                XCTAssertGreaterThan(moved, raw.frames.count * 20, label + ": the positions really were filtered")
            }
        }
    }

    /// A joint that is missing for a single frame, and one that is missing for a long stretch, are both still
    /// missing afterwards — nothing is filled in.
    func testMissingJointsStayMissing() throws {
        var raw = try Runs.treadmill(fps: 120, seconds: 3).track
        raw.frames[50].joints[.leftKnee] = nil
        for position in 100..<200 { raw.frames[position].joints[.rightWrist] = nil }
        for position in raw.frames.indices { raw.frames[position].joints[.leftEar] = nil }
        raw.frames[0].joints[.nose] = nil
        raw.frames[raw.frames.count - 1].joints[.nose] = nil
        let smoothed = PoseSmoother().smooth(raw)
        XCTAssertNil(smoothed.frames[50].joints[.leftKnee])
        XCTAssertNotNil(smoothed.frames[49].joints[.leftKnee])
        XCTAssertNotNil(smoothed.frames[51].joints[.leftKnee])
        XCTAssertTrue((100..<200).allSatisfy { smoothed.frames[$0].joints[.rightWrist] == nil })
        XCTAssertNotNil(smoothed.frames[99].joints[.rightWrist])
        XCTAssertNotNil(smoothed.frames[200].joints[.rightWrist])
        XCTAssertTrue(smoothed.frames.allSatisfy { $0.joints[.leftEar] == nil })
        XCTAssertNil(smoothed.frames.first?.joints[.nose])
        XCTAssertNil(smoothed.frames.last?.joints[.nose])
        for (after, before) in zip(smoothed.frames, raw.frames) {
            XCTAssertEqual(Set(after.joints.keys), Set(before.joints.keys))
        }
    }

    func testEmptyAndSingleFrameTracksComeBackUnchanged() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        let empty = track([], like: run.track)
        XCTAssertEqual(PoseSmoother().smooth(empty), empty)
        XCTAssertEqual(PoseSmoother().passRanges(in: empty), [])
        let single = track([run.track.frames[7]], like: run.track)
        XCTAssertEqual(PoseSmoother().smooth(single), single)
        XCTAssertEqual(PoseSmoother().passRanges(in: single), [0..<1])
    }

    func testSmoothingIsDeterministic() throws {
        let raw = try noisyRun(.outdoor).track
        XCTAssertEqual(PoseSmoother().smooth(raw), PoseSmoother().smooth(raw))
    }

    // MARK: Passes

    /// "filters restart after a gap (new pass) so smoothing never bleeds across passes": each pass of a two-pass
    /// clip comes out EXACTLY as when it is smoothed on its own, and wrecking one pass leaves the other untouched.
    func testSmoothingNeverBleedsAcrossAGap() throws {
        for fps in [30.0, 60, 120, 240] {
            let raw = try noisyRun(.outdoor, fps: fps).track
            let smoother = PoseSmoother()
            let ranges = smoother.passRanges(in: raw)
            guard ranges.count == 2 else { return XCTFail("\(fps) fps: expected two passes, found \(ranges.count)") }
            let whole = smoother.smooth(raw)
            for range in ranges {
                let alone = smoother.smooth(track(Array(raw.frames[range]), like: raw))
                XCTAssertEqual(Array(whole.frames[range]), alone.frames, "\(fps) fps, pass \(range)")
                XCTAssertNotEqual(alone.frames, Array(raw.frames[range]), "the pass was filtered")
            }

            // Move and enlarge everything in the second pass: the first pass must not change by a single bit.
            var wrecked = raw
            for position in ranges[1] {
                wrecked.frames[position].joints = wrecked.frames[position].joints.mapValues {
                    Keypoint(x: $0.x * 3 + 400, y: $0.y * 0.5 - 90, confidence: $0.confidence)
                }
            }
            let wreckedSmoothed = smoother.smooth(wrecked)
            XCTAssertEqual(Array(wreckedSmoothed.frames[ranges[0]]), Array(whole.frames[ranges[0]]), "\(fps) fps")
            XCTAssertNotEqual(Array(wreckedSmoothed.frames[ranges[1]]), Array(whole.frames[ranges[1]]), "\(fps) fps")
        }
    }

    /// The last frame before a gap and the first frame after it do not pull on each other: without the restart
    /// the forward–backward filter would drag the two ends of a 1.5 s hole towards one another.
    func testFramesOnEitherSideOfAGapAreNotPulledTogether() throws {
        let raw = try noisyRun(.outdoor, fps: 240).track
        let smoother = PoseSmoother()
        let ranges = smoother.passRanges(in: raw)
        guard ranges.count == 2 else { return XCTFail("expected two passes, found \(ranges.count)") }
        let lastOfFirst = ranges[0].upperBound - 1
        let firstOfSecond = ranges[1].lowerBound
        // A filter that ran straight through would be configured like this:
        let bridging = PoseSmoother(configuration: .init(gapSeconds: 10))
        XCTAssertEqual(bridging.passRanges(in: raw).count, 1)
        let separate = smoother.smooth(raw)
        let bridged = bridging.smooth(raw)
        XCTAssertNotEqual(separate.frames[lastOfFirst], bridged.frames[lastOfFirst])
        XCTAssertNotEqual(separate.frames[firstOfSecond], bridged.frames[firstOfSecond])
    }

    /// Passes are split at real gaps only: one or two dropped frames never start a new pass, at any frame rate.
    func testPassRangesSplitAtGapsButNotAtDroppedFrames() throws {
        for fps in [30.0, 60, 120, 240] {
            let smoother = PoseSmoother()
            // Treadmill with frames dropped here and there: one pass.
            var frames = try Runs.treadmill(fps: fps, seconds: 4).track.frames
            let template = try Runs.treadmill(fps: fps, seconds: 4).track
            for position in [80, 60, 59, 31, 30, 10] { frames.remove(at: position) }      // singles and pairs
            XCTAssertEqual(smoother.passRanges(in: track(frames, like: template)), [0..<frames.count], "\(fps) fps")
            // Outdoors: two passes that together cover every frame, split exactly at the hole.
            let outdoor = try noisyRun(.outdoor, fps: fps).track
            let ranges = smoother.passRanges(in: outdoor)
            guard ranges.count == 2 else { return XCTFail("\(fps) fps: expected two passes, found \(ranges.count)") }
            XCTAssertEqual(ranges.first?.lowerBound, 0)
            XCTAssertEqual(ranges.last?.upperBound, outdoor.frames.count)
            XCTAssertEqual(ranges[0].upperBound, ranges[1].lowerBound)
            let hole = outdoor.frames[ranges[1].lowerBound].timestamp - outdoor.frames[ranges[0].upperBound - 1].timestamp
            XCTAssertGreaterThan(hole, 1.0)
        }
    }

    func testGapThresholdIsATenthOfASecondOrThreeAndAHalfFrames() {
        let smoother = PoseSmoother()
        XCTAssertEqual(smoother.gapThreshold(fps: 240), 0.1)
        XCTAssertEqual(smoother.gapThreshold(fps: 120), 0.1)
        XCTAssertEqual(smoother.gapThreshold(fps: 60), 0.1)
        XCTAssertEqual(smoother.gapThreshold(fps: 30), 3.5 / 30, accuracy: 1e-12)
        XCTAssertEqual(smoother.gapThreshold(fps: 0), 0.1)
        XCTAssertEqual(smoother.gapThreshold(fps: .nan), 0.1)
        XCTAssertEqual(PoseSmoother(configuration: .init(gapSeconds: 0.25)).gapThreshold(fps: 240), 0.25)
        XCTAssertEqual(PoseSmoother(configuration: .init(gapSeconds: -1)).gapThreshold(fps: 240), 0.1, "a meaningless override falls back")
    }

    /// The same rule per joint: a joint that was missing for longer than the gap restarts on its own, so what it
    /// did after the hole cannot change what was smoothed before it. A two-frame hole does not restart it.
    func testJointMissingForLongerThanTheGapRestartsItsOwnFilter() throws {
        let raw = try Runs.treadmill(fps: 120, seconds: 3, noise: 2).track
        let smoother = PoseSmoother()
        func smoothedWristBeforeHole(holeLength: Int, shiftAfter: Double) -> [Keypoint?] {
            var edited = raw
            for position in 100..<(100 + holeLength) { edited.frames[position].joints[.rightWrist] = nil }
            for position in (100 + holeLength)..<edited.frames.count {
                edited.frames[position].joints[.rightWrist]?.x += shiftAfter
            }
            return smoother.smooth(edited).frames[0..<100].map { $0.joints[.rightWrist] }
        }
        // 30 frames = 0.25 s: longer than the 0.1 s gap.
        XCTAssertEqual(smoothedWristBeforeHole(holeLength: 30, shiftAfter: 0), smoothedWristBeforeHole(holeLength: 30, shiftAfter: 500))
        // 2 frames: the filter carries on, so the jump afterwards does reach back.
        XCTAssertNotEqual(smoothedWristBeforeHole(holeLength: 2, shiftAfter: 0), smoothedWristBeforeHole(holeLength: 2, shiftAfter: 500))
    }

    /// Without a measurable leg there is no scale for the tuning, and unfiltered is the honest answer.
    func testPassWithNoMeasurableLegIsLeftUnsmoothed() throws {
        var raw = try Runs.treadmill(fps: 120, seconds: 2, noise: 2).track
        for position in raw.frames.indices {
            raw.frames[position].joints[.leftKnee] = nil
            raw.frames[position].joints[.rightKnee] = nil
        }
        XCTAssertNil(PoseQuality.legLengthPixels(in: raw.frames))
        XCTAssertEqual(PoseSmoother().smooth(raw), raw)

        // Knees that are there but not trusted do not count either.
        var faint = try Runs.treadmill(fps: 120, seconds: 2, noise: 2).track
        for position in faint.frames.indices {
            for joint in [JointName.leftKnee, .rightKnee] { faint.frames[position].joints[joint]?.confidence = 0.2 }
        }
        XCTAssertEqual(PoseSmoother().smooth(faint), faint)
        XCTAssertNotEqual(PoseSmoother(configuration: .init(legJointConfidence: 0.1)).smooth(faint), faint)
    }
}
