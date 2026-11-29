import Core
import TestSupport
import XCTest
@testable import GaitKit

final class PassSegmentationTests: XCTestCase {
    // MARK: Treadmill

    /// "A treadmill clip is ONE pass."
    func testTreadmillIsExactlyOnePassCoveringTheWholeTrack() throws {
        let run = try SyntheticClips.treadmill()
        let analysis = SyntheticClips.analyze(run)
        XCTAssertEqual(analysis.passes.count, 1)
        XCTAssertEqual(analysis.passes[0].firstFrameIndex, 0)
        XCTAssertEqual(analysis.passes[0].lastFrameIndex, run.track.frames.count - 1)
        XCTAssertEqual(analysis.passes, run.truth.passes)
    }

    /// Even with long stretches of no detection, a treadmill clip stays one pass.
    func testTreadmillWithDetectionGapsIsStillOnePass() throws {
        let run = try SyntheticClips.treadmill(seconds: 6)
        var track = run.track
        track.frames.removeAll { $0.timestamp > 2 && $0.timestamp < 3 }
        let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: run.capture, profile: run.profile))
        XCTAssertEqual(analysis.passes.count, 1)
        XCTAssertEqual(analysis.passes[0].lastFrameIndex, track.frames.count - 1)
        XCTAssertGreaterThan(analysis.steps.count, 6, "both sides of the gap still yield steps")
        for step in analysis.steps {
            guard let toeOff = step.toeOff else { continue }
            XCTAssertFalse(step.initialContact.time < 2 && toeOff.time > 3, "no stance is invented across the gap")
        }
    }

    /// Treadmill direction is the FACING direction, estimated from the motion itself (planted feet ride the belt
    /// backward) — tested for both facings.
    func testTreadmillFacingDirectionAndNearSideForBothFacings() throws {
        for (nearSide, direction) in [(BodySide.right, TravelDirection.leftToRight), (.left, .rightToLeft)] {
            let run = try SyntheticClips.treadmill { $0.treadmillNearSide = nearSide }
            let analysis = SyntheticClips.analyze(run)
            XCTAssertEqual(analysis.passes.map(\.direction), [direction])
            XCTAssertEqual(analysis.passes.map(\.nearSide), [nearSide])
            XCTAssertEqual(analysis.travelDirection, direction)
            XCTAssertEqual(analysis.nearSide, nearSide)
        }
    }

    /// The facing direction comes from the motion, not from the confidences: with both legs equally confident
    /// (a near-tie) the direction is still right, and the geometric prior then gives the near side.
    func testFacingDirectionDoesNotDependOnConfidences() throws {
        for (nearSide, direction) in [(BodySide.right, TravelDirection.leftToRight), (.left, .rightToLeft)] {
            let run = try SyntheticClips.treadmill {
                $0.treadmillNearSide = nearSide
                $0.farConfidence = $0.nearConfidence
                $0.occlusionDipDepth = 0
            }
            let analysis = SyntheticClips.analyze(run)
            XCTAssertEqual(analysis.passes.first?.direction, direction)
            XCTAssertEqual(analysis.passes.first?.nearSide, nearSide, "near-tie: travelling/facing image-right shows the right side")
        }
    }

    // MARK: Outdoor

    func testOutdoorOutAndBackGivesTwoPassesWithOppositeDirectionsAndNearSides() throws {
        for first in [TravelDirection.leftToRight, .rightToLeft] {
            let run = try SyntheticClips.outdoor { $0.firstPassDirection = first }
            let analysis = SyntheticClips.analyze(run)
            XCTAssertEqual(analysis.passes, run.truth.passes, "first pass \(first.rawValue)")
            XCTAssertEqual(analysis.passes.count, 2)
            XCTAssertEqual(analysis.passes[0].direction, first)
            XCTAssertNotEqual(analysis.passes[0].direction, analysis.passes[1].direction)
            XCTAssertEqual(analysis.passes[0].nearSide, first == .leftToRight ? .right : .left)
            XCTAssertNotEqual(analysis.passes[0].nearSide, analysis.passes[1].nearSide)
            XCTAssertNil(analysis.travelDirection, "passes disagree")
            XCTAssertNil(analysis.nearSide)
        }
    }

    func testOutdoorPassesAcrossTheGridMatchGroundTruth() throws {
        for fps in SyntheticClips.frameRates {
            for preset in SyntheticClips.presets {
                let run = try SyntheticClips.run(SyntheticClips.config(preset.config, fps: fps, environment: .outdoor, footKeypoints: false))
                let analysis = SyntheticClips.analyze(run)
                XCTAssertEqual(analysis.passes, run.truth.passes, "\(preset.name) at \(fps) fps")
            }
        }
    }

    func testTreadmillPassesAcrossTheGridMatchGroundTruth() throws {
        for fps in SyntheticClips.frameRates {
            for preset in SyntheticClips.presets {
                let run = try SyntheticClips.run(SyntheticClips.config(preset.config, fps: fps, environment: .treadmill, footKeypoints: false))
                XCTAssertEqual(SyntheticClips.analyze(run).passes, run.truth.passes, "\(preset.name) at \(fps) fps")
            }
        }
    }

    /// "split where the runner is absent (timestamp gap larger than a configurable threshold)".
    func testGapThresholdIsConfigurable() throws {
        let run = try SyntheticClips.outdoor { $0.gapSeconds = 0.6 }
        XCTAssertEqual(SyntheticClips.analyze(run).passes.count, 2)
        // Same direction on both passes: only the gap can separate them.
        let sameWay = try SyntheticClips.outdoor {
            $0.gapSeconds = 0.6
            $0.alternatingDirections = false
        }
        XCTAssertEqual(SyntheticClips.analyze(sameWay).passes.count, 2)
        var tolerant = GaitConfiguration()
        tolerant.passGapSeconds = 2
        // With the threshold above the gap the two same-way crossings are one stretch; the jump back to the
        // entry side then reads as a reversal, so there are still never fewer passes than crossings.
        XCTAssertGreaterThanOrEqual(SyntheticClips.analyze(sameWay, configuration: tolerant).passes.count, 2)
    }

    /// "or the travel direction reverses": a turn-around inside the frame with no gap in the detections.
    func testDirectionReversalWithoutAGapSplitsThePass() {
        let fps = 60.0
        var frames: [PoseFrame] = []
        // Hips travel right for 2 s, then back left for 2 s, with a little jitter; never out of frame.
        for index in 0..<240 {
            let time = Double(index) / fps
            let x = time <= 2 ? 300 + 500 * time : 1300 - 500 * (time - 2)
            let jitter = index % 2 == 0 ? 1.5 : -1.5
            frames.append(PoseFrame(index: index, timestamp: time, joints: [
                .leftHip: Keypoint(x: x + jitter, y: 500, confidence: 0.9),
                .rightHip: Keypoint(x: x + jitter, y: 500, confidence: 0.6),
            ]))
        }
        let track = PoseTrack(frames: frames, nominalFPS: fps, imageSize: PixelSize(width: 1920, height: 1080), hasFootKeypoints: false, source: .fixture)
        let spans = PassSegmenter(configuration: GaitConfiguration()).spans(track: track, environment: .outdoor, axes: GravityAxes(gravityDown: .imageDown))
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(spans[0].lowerBound, 0)
        XCTAssertEqual(Double(spans[0].upperBound), 120, accuracy: 2, "the split is at the turning point")
        XCTAssertEqual(spans[1].lowerBound, spans[0].upperBound + 1)
        XCTAssertEqual(spans[1].upperBound, 239)

        let capture = Samples.captureMetadata(environment: .outdoor, fps: fps)
        let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: capture, profile: Samples.runnerProfile()))
        XCTAssertEqual(analysis.passes.map(\.direction), [.leftToRight, .rightToLeft])
        // Confidence decides the near side here (left hip far more confident), not the geometric prior.
        XCTAssertEqual(analysis.passes.map(\.nearSide), [.left, .left])
        XCTAssertTrue(analysis.steps.isEmpty, "hips alone give no steps, and that is a valid answer")
    }

    func testSmallBackAndForthIsNotAReversal() {
        let fps = 60.0
        let frames: [PoseFrame] = (0..<180).map { index in
            let time = Double(index) / fps
            // Travelling right with a ±40 px wobble (well under 8 % of the frame width).
            let x = 200 + 400 * time + 40 * sin(time * 9)
            return PoseFrame(index: index, timestamp: time, joints: [.root: Keypoint(x: x, y: 500, confidence: 0.9)])
        }
        let track = PoseTrack(frames: frames, nominalFPS: fps, imageSize: PixelSize(width: 1920, height: 1080), hasFootKeypoints: false, source: .fixture)
        let spans = PassSegmenter(configuration: GaitConfiguration()).spans(track: track, environment: .outdoor, axes: GravityAxes(gravityDown: .imageDown))
        XCTAssertEqual(spans, [0...179])
    }

    func testStrayDetectionsShorterThanTheMinimumAreNotPasses() throws {
        let run = try SyntheticClips.outdoor(fps: 60)
        var track = run.track
        // Three stray frames two seconds after the clip.
        let last = try XCTUnwrap(track.frames.last)
        for extra in 0..<3 {
            var frame = last
            frame.index += 1000 + extra
            frame.timestamp += 2 + Double(extra) / 60
            track.frames.append(frame)
        }
        let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: run.capture, profile: run.profile))
        XCTAssertEqual(analysis.passes, run.truth.passes)
    }

    func testEmptyTrackHasNoPasses() {
        let track = PoseTrack(frames: [], nominalFPS: 120, imageSize: PixelSize(width: 1920, height: 1080), hasFootKeypoints: false, source: .fixture)
        for environment in CaptureEnvironment.allCases {
            XCTAssertTrue(PassSegmenter(configuration: GaitConfiguration()).spans(track: track, environment: environment,
                                                                                 axes: GravityAxes(gravityDown: .imageDown)).isEmpty)
        }
    }

    // MARK: Near side (§4.6.5)

    /// "The near leg is the one with the larger mean keypoint confidence and less occlusion."
    func testNearSideFollowsConfidenceEvenAgainstTheGeometricPrior() throws {
        // Facing image-right would suggest the right side; make the LEFT leg the confident one.
        let run = try SyntheticClips.treadmill()
        var track = run.track
        for index in track.frames.indices {
            for side in BodySide.allCases {
                for joint in [JointName.hip(side), .knee(side), .ankle(side)] {
                    track.frames[index].joints[joint]?.confidence = side == .left ? 0.9 : 0.5
                }
            }
        }
        let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: run.capture, profile: run.profile))
        XCTAssertEqual(analysis.passes.first?.direction, .leftToRight)
        XCTAssertEqual(analysis.passes.first?.nearSide, .left)
        XCTAssertTrue(analysis.steps.contains { $0.side == .left && $0.isNearSide })
        XCTAssertFalse(analysis.steps.contains { $0.side == .right && $0.isNearSide })
    }

    /// "less occlusion": a leg whose joints are often missing scores lower, at equal confidence when seen.
    func testOcclusionLowersALegsScore() {
        var frames: [PoseFrame] = []
        for index in 0..<100 {
            var joints: [JointName: Keypoint] = [:]
            for joint in [JointName.leftHip, .leftKnee, .leftAnkle] { joints[joint] = Keypoint(x: 1, y: 1, confidence: 0.8) }
            // The right leg is detected with the same confidence, but only in 3 frames out of 4.
            if index % 4 != 0 {
                for joint in [JointName.rightHip, .rightKnee, .rightAnkle] { joints[joint] = Keypoint(x: 1, y: 1, confidence: 0.8) }
            }
            frames.append(PoseFrame(index: index, timestamp: Double(index) / 60, joints: joints))
        }
        XCTAssertEqual(NearSideSelector.legConfidence(.left, frames: frames, span: 0...99) ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertEqual(NearSideSelector.legConfidence(.right, frames: frames, span: 0...99) ?? 0, 0.6, accuracy: 1e-9)
        let choice = NearSideSelector(tieMargin: 0.05).nearSide(frames: frames, span: 0...99, direction: .leftToRight)
        XCTAssertEqual(choice, NearSideSelector.Choice(side: .left, usedGeometricPrior: false))
    }

    /// The geometric prior (travelling/facing image-right shows the runner's right side) only breaks near-ties.
    func testGeometricPriorOnlyBreaksNearTies() {
        func frames(left: Double, right: Double) -> [PoseFrame] {
            (0..<10).map { index in
                var joints: [JointName: Keypoint] = [:]
                for joint in [JointName.leftHip, .leftKnee, .leftAnkle] { joints[joint] = Keypoint(x: 0, y: 0, confidence: left) }
                for joint in [JointName.rightHip, .rightKnee, .rightAnkle] { joints[joint] = Keypoint(x: 0, y: 0, confidence: right) }
                return PoseFrame(index: index, timestamp: Double(index), joints: joints)
            }
        }
        let selector = NearSideSelector(tieMargin: 0.05)
        // Near-tie (difference 0.02 < 0.05): the prior decides.
        XCTAssertEqual(selector.nearSide(frames: frames(left: 0.80, right: 0.78), span: 0...9, direction: .leftToRight),
                       NearSideSelector.Choice(side: .right, usedGeometricPrior: true))
        XCTAssertEqual(selector.nearSide(frames: frames(left: 0.78, right: 0.80), span: 0...9, direction: .rightToLeft),
                       NearSideSelector.Choice(side: .left, usedGeometricPrior: true))
        // Clear difference (0.10): confidence decides, whatever the direction.
        for direction in TravelDirection.allCases {
            XCTAssertEqual(selector.nearSide(frames: frames(left: 0.80, right: 0.70), span: 0...9, direction: direction),
                           NearSideSelector.Choice(side: .left, usedGeometricPrior: false))
        }
        XCTAssertEqual(NearSideSelector.geometricPrior(for: .leftToRight), .right)
        XCTAssertEqual(NearSideSelector.geometricPrior(for: .rightToLeft), .left)
    }

    /// The rear view has no near side; gait events from behind arrive with the v1.1 pass.
    func testRearViewHasNoNearSideAndNoSteps() throws {
        let run = try SyntheticClips.treadmill()
        var capture = run.capture
        capture.view = .rear
        let analysis = GaitAnalyzer().analyze(GaitInput(track: run.track, capture: capture, profile: run.profile))
        XCTAssertEqual(analysis.passes.count, 1)
        XCTAssertNil(analysis.passes[0].nearSide)
        XCTAssertTrue(analysis.steps.isEmpty)
        XCTAssertFalse(analysis.usedFootKeypoints)
    }
}
