import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Spec §4.2 S11: "overground: hipMid travel ÷ time (scaled); treadmill: entered belt speed".
final class SpeedTests: XCTestCase {
    func testTreadmillSpeedIsTheEnteredBeltSpeed() throws {
        for speed in [2.5, 3.3, 5.0] {
            let run = try SyntheticClips.run(SyntheticClips.config(.treadmill(beltSpeed: speed), fps: 120, environment: .treadmill, footKeypoints: false))
            let analysis = SyntheticClips.analyze(run)
            XCTAssertEqual(analysis.speedMetersPerSecond, speed)
            XCTAssertEqual(analysis.speedSource, .treadmillEntered)
        }
    }

    /// "nil when not entered": a treadmill speed is never estimated from the picture.
    func testTreadmillSpeedIsNilWhenNotEntered() throws {
        let run = try SyntheticClips.treadmill()
        var capture = run.capture
        capture.treadmillBeltSpeedMetersPerSecond = nil
        let analysis = GaitAnalyzer().analyze(GaitInput(track: run.track, capture: capture, profile: run.profile))
        XCTAssertNil(analysis.speedMetersPerSecond)
        XCTAssertNil(analysis.speedSource)
        XCTAssertNotNil(analysis.scale)
        XCTAssertGreaterThan(analysis.validSteps.count, 6, "events still work: the belt is read off the planted feet")
    }

    /// Stated tolerance: 1 % on clean perpendicular clips, 2.5 % with detector noise, and 2 % around
    /// speed × cos(yaw) for the yawed camera (foreshortening is not corrected here).
    func testOutdoorSpeedMatchesGroundTruthAcrossTheGrid() throws {
        for fps in SyntheticClips.frameRates {
            for preset in SyntheticClips.presets {
                let run = try SyntheticClips.run(SyntheticClips.config(preset.config, fps: fps, environment: .outdoor, footKeypoints: false))
                let analysis = SyntheticClips.analyze(run)
                let truth = try XCTUnwrap(run.truth.value(.speed))
                let speed = try XCTUnwrap(analysis.speedMetersPerSecond, "\(preset.name) \(fps)")
                XCTAssertEqual(analysis.speedSource, .overgroundTracked)
                if preset.name == "yawed" {
                    let foreshortened = truth * cos(SyntheticClips.yawDegrees * Double.pi / 180)
                    XCTAssertEqual(speed, foreshortened, accuracy: 0.02 * truth, "\(preset.name) \(fps)")
                } else {
                    XCTAssertEqual(speed, truth, accuracy: (preset.isNoisy ? 0.025 : 0.01) * truth, "\(preset.name) \(fps)")
                }
            }
        }
    }

    func testOutdoorSpeedIsTheMedianAcrossPasses() {
        let scale = ScaleEstimate(metersPerPixel: 0.005, method: .standingHeight, relativeUncertainty: 0.03)
        let estimator = SpeedEstimator()
        // Three passes at 600, 640 and 2000 px/s (one wild): the median, 640 px/s, is 3.2 m/s.
        let result = estimator.estimate(environment: .outdoor, enteredBeltSpeed: nil, hipSpeedsPixelsPerSecond: [640, 2000, 600], scale: scale)
        XCTAssertEqual(result.metersPerSecond ?? 0, 3.2, accuracy: 1e-12)
        XCTAssertEqual(result.source, .overgroundTracked)
        // No scale or no pass: no speed. An entered belt speed is ignored outdoors.
        XCTAssertEqual(estimator.estimate(environment: .outdoor, enteredBeltSpeed: 3, hipSpeedsPixelsPerSecond: [640], scale: nil),
                       SpeedEstimator.Result(metersPerSecond: nil, source: nil))
        XCTAssertEqual(estimator.estimate(environment: .outdoor, enteredBeltSpeed: 3, hipSpeedsPixelsPerSecond: [], scale: scale),
                       SpeedEstimator.Result(metersPerSecond: nil, source: nil))
        // Treadmill: the entered speed, whatever the hips do; nonsense entries are not a speed.
        XCTAssertEqual(estimator.estimate(environment: .treadmill, enteredBeltSpeed: 3.3, hipSpeedsPixelsPerSecond: [5], scale: scale),
                       SpeedEstimator.Result(metersPerSecond: 3.3, source: .treadmillEntered))
        for bad in [0.0, -2, .nan, .infinity] {
            XCTAssertNil(estimator.estimate(environment: .treadmill, enteredBeltSpeed: bad, hipSpeedsPixelsPerSecond: [], scale: scale).metersPerSecond)
        }
    }

    /// The fit is robust: a few wild hip detections do not tilt it.
    func testHipVelocityFitIgnoresAFewWildDetections() throws {
        let fps = 60.0
        var frames: [PoseFrame] = (0..<120).map { index in
            let time = Double(index) / fps
            return PoseFrame(index: index, timestamp: time, joints: [
                .leftHip: Keypoint(x: 100 + 630 * time, y: 500, confidence: 0.9),
                .rightHip: Keypoint(x: 104 + 630 * time, y: 500, confidence: 0.6),
            ])
        }
        for index in [10, 55, 90] { frames[index].joints[.leftHip]?.x += 900 }
        let axes = GravityAxes(gravityDown: .imageDown)
        let velocity = try XCTUnwrap(HipTravel.horizontalVelocity(frames: frames, span: 0...119, excluding: [], axes: axes, minimumConfidence: 0.05))
        XCTAssertEqual(velocity, 630, accuracy: 630 * 0.005)
        // Right-to-left is negative.
        let reversed = frames.map { frame -> PoseFrame in
            var copy = frame
            for (joint, keypoint) in frame.joints { copy.joints[joint] = Keypoint(x: 1920 - keypoint.x, y: keypoint.y, confidence: keypoint.confidence) }
            return copy
        }
        XCTAssertEqual(try XCTUnwrap(HipTravel.horizontalVelocity(frames: reversed, span: 0...119, excluding: [], axes: axes, minimumConfidence: 0.05)),
                       -630, accuracy: 630 * 0.005)
        XCTAssertNil(HipTravel.horizontalVelocity(frames: frames, span: 0...1, excluding: [], axes: axes, minimumConfidence: 0.05), "too few frames")
    }

    func testHipReferencePrefersHipMidThenRootThenEitherHip() {
        var frame = PoseFrame(index: 0, timestamp: 0, joints: [
            .leftHip: Keypoint(x: 10, y: 0, confidence: 0.9), .rightHip: Keypoint(x: 20, y: 0, confidence: 0.9),
            .root: Keypoint(x: 99, y: 0, confidence: 0.9),
        ])
        XCTAssertEqual(HipTravel.reference(in: frame, minimumConfidence: 0.05)?.x, 15)
        frame.joints[.rightHip] = nil
        XCTAssertEqual(HipTravel.reference(in: frame, minimumConfidence: 0.05)?.x, 99)
        frame.joints[.root] = nil
        XCTAssertEqual(HipTravel.reference(in: frame, minimumConfidence: 0.05)?.x, 10)
        frame.joints[.leftHip]?.confidence = 0.01
        XCTAssertNil(HipTravel.reference(in: frame, minimumConfidence: 0.05))
    }
}
