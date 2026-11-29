import Core
import TestSupport
import XCTest
@testable import PoseKit

/// What smoothing does to the numbers: less jitter, the same mean position, no delay — at every frame-rate tier.
/// Clips: the synthetic runner at 3.3 m/s for 8 s, on a treadmill and outdoors, with Gaussian keypoint jitter of
/// 3 px on every joint (about 1 % of the treadmill runner's leg length, 2 % of the outdoor runner's).
final class PoseSmootherAccuracyTests: XCTestCase {
    private static let frameRates: [Double] = [30, 60, 120, 240]
    private static let noisePixels = 3.0

    private func makeRun(_ environment: CaptureEnvironment, fps: Double, noise: Double = PoseSmootherAccuracyTests.noisePixels) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.typical(speed: 3.3)
        config.environment = environment
        config.fps = fps
        config.durationSeconds = 8
        config.passCount = 2
        config.keypointNoisePixels = noise
        config.seed = 77
        return try SyntheticRunner(config: config).generate()
    }

    /// Jitter that survives smoothing, as a share of the jitter that went in (RMS error against the noise-free
    /// clip, all joints). Stated bounds: 30 fps < 0.95 (nearly pass-through by design — too few samples to smooth
    /// honestly), 60 fps < 0.78, 120 fps < 0.62, 240 fps < 0.48. Measured: about 0.85 / 0.66 / 0.50 / 0.38.
    func testNoiseIsReducedAtEveryFrameRate() throws {
        let bounds: [Double: Double] = [30: 0.95, 60: 0.78, 120: 0.62, 240: 0.48]
        for environment in CaptureEnvironment.allCases {
            for fps in Self.frameRates {
                let run = try makeRun(environment, fps: fps)
                let smoothed = PoseSmoother().smooth(run.track)
                let before = TrackComparison(track: run.track, reference: run.cleanTrack).rmsDifference
                let after = TrackComparison(track: smoothed, reference: run.cleanTrack).rmsDifference
                XCTAssertEqual(before, Self.noisePixels, accuracy: 0.15, "the clip really has 3 px of jitter")
                XCTAssertLessThan(after / before, try XCTUnwrap(bounds[fps]), "\(environment), \(fps) fps")
                XCTAssertGreaterThan(after / before, 0.25, "\(environment), \(fps) fps: suspiciously good")
            }
        }
    }

    /// Smoothing must not move a joint's average position: for every joint coordinate the mean of the smoothed
    /// track is within 0.1 px of the mean of the raw track (measured: under 0.03 px), and so it is no further
    /// from the true mean than the raw track was (plus that 0.1 px).
    func testMeanPositionIsNotBiased() throws {
        for environment in CaptureEnvironment.allCases {
            for fps in Self.frameRates {
                let run = try makeRun(environment, fps: fps)
                let smoothed = PoseSmoother().smooth(run.track)
                let label = "\(environment), \(fps) fps"
                XCTAssertLessThan(TrackComparison(track: smoothed, reference: run.track).largestMeanOffset, 0.1, label)
                let rawOffset = TrackComparison(track: run.track, reference: run.cleanTrack).largestMeanOffset
                let smoothedOffset = TrackComparison(track: smoothed, reference: run.cleanTrack).largestMeanOffset
                XCTAssertLessThan(smoothedOffset, rawOffset + 0.1, label)
            }
        }
    }

    /// Stated bound: the smoothed track trails the true motion by less than 1 ms at every frame rate — under a
    /// quarter of a frame even at 240 fps (4.2 ms per frame). Measured: under 0.2 ms.
    /// The same measurement on a track delayed by one frame reads about one frame interval, so it can see a lag.
    func testSmoothedTrackDoesNotLagTheMotion() throws {
        for environment in CaptureEnvironment.allCases {
            for fps in Self.frameRates {
                let run = try makeRun(environment, fps: fps)
                let smoothed = PoseSmoother().smooth(run.track)
                let label = "\(environment), \(fps) fps"
                let lag = TrackComparison(track: smoothed, reference: run.cleanTrack).lagSeconds
                XCTAssertLessThan(abs(lag), 0.001, label)

                let delayed = TrackComparison(track: smoothed.delayedByOneFrame, reference: run.cleanTrack).lagSeconds
                XCTAssertEqual(delayed, 1 / fps, accuracy: 0.35 / fps, label + ": a one-frame delay must be visible")
            }
        }
    }

    /// With no jitter to remove, smoothing should leave the motion alone: the noise-free clip changes by less
    /// than 0.3 % of leg length RMS (peaks are not flattened) and by less than 0.05 ms in time.
    func testNoiseFreeMotionIsBarelyChanged() throws {
        for environment in CaptureEnvironment.allCases {
            for fps in Self.frameRates {
                let run = try makeRun(environment, fps: fps, noise: 0)
                XCTAssertEqual(run.track, run.cleanTrack)
                let legLength = try XCTUnwrap(PoseQuality.legLengthPixels(in: run.track.frames))
                let smoothed = PoseSmoother().smooth(run.track)
                let comparison = TrackComparison(track: smoothed, reference: run.track)
                let label = "\(environment), \(fps) fps"
                XCTAssertLessThan(comparison.rmsDifference / legLength, 0.003, label)
                XCTAssertGreaterThan(comparison.rmsDifference, 0, label + ": the filter did run")
                XCTAssertLessThan(abs(comparison.lagSeconds), 0.00005, label)
            }
        }
    }

    /// The smoother is Core's recommended tuning, applied the way contract B6 prescribes: zero-phase mode, scaled
    /// by the leg length in pixels. Checked value for value against a direct call for a few joints.
    func testAppliesCoreRecommendedZeroPhaseTuningScaledByLegLength() throws {
        for fps in Self.frameRates {
            let run = try makeRun(.treadmill, fps: fps)
            let frames = run.track.frames
            let legLength = try XCTUnwrap(PoseQuality.legLengthPixels(in: frames))
            XCTAssertEqual(legLength, 292, accuracy: 6, "thigh + shank of a 1.75 m runner filling 55 % of a 1080 px frame")
            let timestamps = frames.map(\.timestamp)
            let smoothed = PoseSmoother().smooth(run.track)
            for joint in [JointName.rightAnkle, .leftKnee, .nose, .rightHeel] {
                let rawX = try frames.map { try XCTUnwrap($0.joints[joint]).x }
                let rawY = try frames.map { try XCTUnwrap($0.joints[joint]).y }
                let expectedX = OneEuroFilter.smooth(rawX, timestamps: timestamps, fps: fps, signalUnitsPerLegLength: legLength, mode: .zeroPhase)
                let expectedY = OneEuroFilter.smooth(rawY, timestamps: timestamps, fps: fps, signalUnitsPerLegLength: legLength, mode: .zeroPhase)
                XCTAssertEqual(smoothed.frames.map { $0.joints[joint]?.x ?? .nan }, expectedX, "\(joint) x, \(fps) fps")
                XCTAssertEqual(smoothed.frames.map { $0.joints[joint]?.y ?? .nan }, expectedY, "\(joint) y, \(fps) fps")
                // … and that is neither the live (causal) tuning nor the unscaled tables.
                let causal = OneEuroFilter.smooth(rawX, timestamps: timestamps, fps: fps, signalUnitsPerLegLength: legLength, mode: .causal)
                let unscaled = OneEuroFilter.smooth(rawX, timestamps: timestamps, parameters: .recommended(fps: fps, mode: .zeroPhase), mode: .zeroPhase)
                XCTAssertNotEqual(expectedX, causal)
                XCTAssertNotEqual(expectedX, unscaled)
            }
        }
    }
}
