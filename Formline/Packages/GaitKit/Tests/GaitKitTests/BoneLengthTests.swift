import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Spec §4.6.6: "Bone-length consistency: reject frames where thigh or shank length deviates by more than 12 %
/// from the track median."
final class BoneLengthTests: XCTestCase {
    private func legFrame(_ index: Int, thigh: Double = 100, shank: Double = 100, side: BodySide = .right) -> PoseFrame {
        PoseFrame(index: index, timestamp: Double(index) / 60, joints: [
            .hip(side): Keypoint(x: 500, y: 300, confidence: 0.9),
            .knee(side): Keypoint(x: 500, y: 300 + thigh, confidence: 0.9),
            .ankle(side): Keypoint(x: 500, y: 300 + thigh + shank, confidence: 0.9),
        ])
    }

    func testFramesBeyondTwelvePercentAreRejectedAndFramesWithinAreKept() {
        var frames = (0..<21).map { legFrame($0) }
        frames[3] = legFrame(3, thigh: 113)            // +13 %: rejected
        frames[7] = legFrame(7, thigh: 111.9)          // +11.9 %: kept
        frames[11] = legFrame(11, shank: 87)           // −13 %: rejected
        frames[15] = legFrame(15, shank: 88.1)         // −11.9 %: kept
        let report = BoneLengthChecker(tolerance: 0.12, minimumSampleConfidence: 0.05).check(frames: frames, span: 0...20)
        XCTAssertEqual(report.rejectedFrameIndices, [3, 11])
        XCTAssertEqual(report.legLengthPixels[.right] ?? 0, 200, accuracy: 1e-9)
        XCTAssertNil(report.legLengthPixels[.left], "no left leg in these frames")
    }

    func testToleranceIsConfigurable() {
        var frames = (0..<11).map { legFrame($0) }
        frames[5] = legFrame(5, thigh: 108)
        XCTAssertEqual(BoneLengthChecker(tolerance: 0.12, minimumSampleConfidence: 0.05).check(frames: frames, span: 0...10).rejectedFrameIndices, [])
        XCTAssertEqual(BoneLengthChecker(tolerance: 0.05, minimumSampleConfidence: 0.05).check(frames: frames, span: 0...10).rejectedFrameIndices, [5])
    }

    /// "from that pass's median": a runner twice as near in the second pass is not rejected wholesale.
    func testMedianIsTakenPerPass() {
        let far = (0..<10).map { legFrame($0) }
        let near = (10..<20).map { legFrame($0, thigh: 200, shank: 200) }
        let frames = far + near
        let checker = BoneLengthChecker(tolerance: 0.12, minimumSampleConfidence: 0.05)
        XCTAssertTrue(checker.check(frames: frames, span: 0...9).rejectedFrameIndices.isEmpty)
        XCTAssertTrue(checker.check(frames: frames, span: 10...19).rejectedFrameIndices.isEmpty)
        XCTAssertEqual(checker.check(frames: frames, span: 10...19).legLengthPixels[.right] ?? 0, 400, accuracy: 1e-9)
        // Pooled, half the frames would be "inconsistent" with the other half.
        XCTAssertFalse(checker.check(frames: frames, span: 0...19).rejectedFrameIndices.isEmpty)
    }

    /// The same through the analyzer: two passes filmed at different distances (192 and 140 px per metre) are each
    /// consistent with their own median, so nothing is rejected and both passes yield valid steps.
    func testPassesAtDifferentDistancesDoNotRejectEachOther() throws {
        let near = try SyntheticClips.outdoor(fps: 120) { $0.passCount = 1 }
        let far = try SyntheticClips.outdoor(fps: 120) {
            $0.passCount = 1
            $0.pixelsPerMeter = 140
            $0.firstPassDirection = .rightToLeft
        }
        var track = near.track
        let offset = (near.track.frames.last?.timestamp ?? 0) + 2
        for frame in far.track.frames {
            var later = frame
            later.index += 10_000
            later.timestamp += offset
            track.frames.append(later)
        }
        let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: near.capture, profile: near.profile))
        XCTAssertEqual(analysis.passes.count, 2)
        XCTAssertEqual(analysis.passes.map(\.direction), [.leftToRight, .rightToLeft])
        XCTAssertTrue(analysis.rejectedFrameIndices.isEmpty, "a 27 % difference in size between passes is not a bone-length inconsistency")
        XCTAssertFalse(analysis.steps.contains { $0.rejection == .boneLengthInconsistent })
        XCTAssertGreaterThanOrEqual(analysis.validSteps.filter { $0.passIndex == 0 }.count, 3)
        XCTAssertGreaterThanOrEqual(analysis.validSteps.filter { $0.passIndex == 1 }.count, 3)
        // `legLengthPixels` is the median over passes of the near leg: between the two sizes.
        let legNear = (0.53 - 0.039) * near.config.runnerHeightMeters * 192
        let legFar = (0.53 - 0.039) * far.config.runnerHeightMeters * 140
        XCTAssertEqual(try XCTUnwrap(analysis.legLengthPixels), (legNear + legFar) / 2, accuracy: 1)
    }

    func testAFrameWithAMissingKneeCannotBeCheckedAndIsNotRejected() {
        var frames = (0..<9).map { legFrame($0) }
        frames[4].joints[.rightKnee] = nil
        let report = BoneLengthChecker(tolerance: 0.12, minimumSampleConfidence: 0.05).check(frames: frames, span: 0...8)
        XCTAssertTrue(report.rejectedFrameIndices.isEmpty)
    }

    /// Rejected frames "stay in the track but are never used": the indices are reported, the frame count is
    /// unchanged, and the events do not move.
    func testRejectedFramesAreReportedAndNeverUsedForEvents() throws {
        let run = try SyntheticClips.treadmill(fps: 240)
        let clean = SyntheticClips.analyze(run)
        XCTAssertTrue(clean.rejectedFrameIndices.isEmpty, "a clean rigid-segment runner has consistent bones")
        XCTAssertEqual(clean.rejectedFrameCount, 0)

        // Corrupt the near knee AND ankle in isolated frames in the middle of swing and of stance.
        let nearSide = try XCTUnwrap(clean.nearSide)
        var track = run.track
        let corrupted = [200, 333, 471, 602]
        for index in corrupted {
            track.frames[index].joints[.knee(nearSide)]?.y += 60
            track.frames[index].joints[.ankle(nearSide)]?.x += 150
            track.frames[index].joints[.ankle(nearSide)]?.y -= 90
        }
        let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: run.capture, profile: run.profile))
        XCTAssertEqual(analysis.rejectedFrameIndices, corrupted)
        XCTAssertEqual(analysis.rejectedFrameCount, corrupted.count)
        XCTAssertEqual(analysis.steps.count, clean.steps.count)
        for (step, reference) in zip(analysis.steps, clean.steps) {
            XCTAssertEqual(step.initialContact.time, reference.initialContact.time, accuracy: 0.004,
                           "a wild keypoint in a rejected frame must not move a contact by a frame (4.2 ms)")
            if let toeOff = step.toeOff, let referenceToeOff = reference.toeOff {
                XCTAssertEqual(toeOff.time, referenceToeOff.time, accuracy: 0.004)
            }
        }
        // The same corruption with the check switched off does disturb the events: the check is what protects them.
        var lax = GaitConfiguration()
        lax.boneLengthTolerance = 10
        let unprotected = GaitAnalyzer(configuration: lax).analyze(GaitInput(track: track, capture: run.capture, profile: run.profile))
        XCTAssertTrue(unprotected.rejectedFrameIndices.isEmpty)
        let moved = zip(unprotected.steps, clean.steps).contains { abs($0.initialContact.time - $1.initialContact.time) > 0.004 }
            || unprotected.steps.count != clean.steps.count
            || zip(unprotected.steps, clean.steps).contains { abs(($0.toeOff?.time ?? 0) - ($1.toeOff?.time ?? 0)) > 0.004 }
        XCTAssertTrue(moved, "without the bone-length check the corrupted frames leak into the events")
    }

    func testLegLengthPixelsIsTheNearLegsThighPlusShank() throws {
        let run = try SyntheticClips.treadmill()
        let analysis = SyntheticClips.analyze(run)
        // Thigh + shank = leg length − ankle height = (0.53 − 0.039) × height.
        let expected = (0.53 - 0.039) * run.config.runnerHeightMeters / run.truth.metersPerPixel
        XCTAssertEqual(try XCTUnwrap(analysis.legLengthPixels), expected, accuracy: expected * 0.002)
    }
}
