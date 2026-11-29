import Core
import XCTest
@testable import TestSupport

/// The detector model: confidences, occlusion dips, noise and dropout statistics, determinism, speed.
final class SyntheticDetectorTests: XCTestCase {
    // MARK: Confidence

    func testNearSideJointsAreMoreConfidentThanFarSideJoints() throws {
        let config = Runs.short(.typical, seconds: 2)
        let run = try Runs.generate(config)
        for frame in run.cleanTrack.frames {
            for joint in JointName.allCases {
                let confidence = try XCTUnwrap(frame[joint]?.confidence, joint.rawValue)
                switch joint.side {
                case .right?, nil: XCTAssertEqual(confidence, config.nearConfidence, "near and mid-line joints: \(joint.rawValue)")
                case .left?:
                    XCTAssertLessThanOrEqual(confidence, config.farConfidence + 1e-12, joint.rawValue)
                    XCTAssertGreaterThanOrEqual(confidence, config.farConfidence * (1 - config.occlusionDipDepth) - 1e-12, joint.rawValue)
                }
            }
        }
        XCTAssertEqual(run.track, run.cleanTrack, "with no noise, jitter or dropout the delivered track is the clean one")
    }

    /// "Occlusion dip: far-limb confidence drops while it passes behind the near limb."
    func testFarLimbConfidenceDipsWhileItPassesBehindTheNearLimb() throws {
        let config = Runs.short(.typical, seconds: 3)
        let run = try Runs.generate(config)
        let scale = config.resolvedPixelsPerMeter
        for joint in [JointName.leftKnee, .leftAnkle] {
            let confidences = run.cleanTrack.frames.compactMap { $0[joint]?.confidence }
            XCTAssertEqual(try XCTUnwrap(confidences.max()), config.farConfidence, accuracy: 1e-12, "unoccluded most of the time")
            XCTAssertLessThan(try XCTUnwrap(confidences.min()), config.farConfidence * 0.75, "\(joint.rawValue) dips when the legs cross")
        }
        // The dip happens exactly when the far knee is within the occlusion radius of the near leg, and is deepest on it.
        for frame in run.cleanTrack.frames {
            let knee = try XCTUnwrap(frame.position(.leftKnee))
            let distance = min(Self.distance(knee, try XCTUnwrap(frame.position(.rightHip)), try XCTUnwrap(frame.position(.rightKnee))),
                               Self.distance(knee, try XCTUnwrap(frame.position(.rightKnee)), try XCTUnwrap(frame.position(.rightAnkle))),
                               Self.distance(knee, try XCTUnwrap(frame.position(.rightHeel)), try XCTUnwrap(frame.position(.rightBigToe)))) / scale
            let confidence = frame.confidence(.leftKnee)
            if distance >= config.occlusionRadiusMeters {
                XCTAssertEqual(confidence, config.farConfidence, accuracy: 1e-12)
            } else {
                XCTAssertLessThan(confidence, config.farConfidence)
            }
        }
        // Far wrist behind the trunk.
        XCTAssertLessThan(try XCTUnwrap(run.cleanTrack.frames.compactMap { $0[.leftWrist]?.confidence }.min()), config.farConfidence * 0.8)

        var noDip = config
        noDip.occlusionDipDepth = 0
        let flat = try Runs.generate(noDip)
        XCTAssertTrue(flat.cleanTrack.frames.allSatisfy { $0.confidence(.leftKnee) == config.farConfidence })
    }

    private static func distance(_ point: Vector2, _ a: Vector2, _ b: Vector2) -> Double {
        let segment = b - a
        let t = min(1, max(0, (point - a).dot(segment) / segment.dot(segment)))
        return point.distance(to: a + segment * t)
    }

    // MARK: Noise and dropout statistics

    /// Guarantee: "noise/dropout statistics match the config" — keypoint noise is zero-mean Gaussian with the
    /// configured standard deviation per coordinate (far side scaled by the multiplier).
    func testKeypointNoiseHasTheConfiguredStandardDeviation() throws {
        var config = SyntheticRunnerConfig()
        config.durationSeconds = 6
        config.keypointNoisePixels = 3
        config.farSideNoiseMultiplier = 2
        let run = try Runs.generate(config)
        XCTAssertEqual(run.track.frames.count, run.cleanTrack.frames.count)
        var near: [Double] = [], far: [Double] = []
        for (noisy, clean) in zip(run.track.frames, run.cleanTrack.frames) {
            XCTAssertEqual(noisy.index, clean.index)
            XCTAssertEqual(noisy.timestamp, clean.timestamp)
            for joint in JointName.allCases {
                let a = try XCTUnwrap(noisy[joint]), b = try XCTUnwrap(clean[joint])
                XCTAssertEqual(a.confidence, b.confidence, "no jitter configured")
                if joint.side == .left { far += [a.x - b.x, a.y - b.y] } else { near += [a.x - b.x, a.y - b.y] }
            }
        }
        XCTAssertGreaterThan(near.count, 30_000)
        XCTAssertEqual(try XCTUnwrap(Stats.standardDeviation(near)), 3, accuracy: 0.06, "±2 % of σ")
        XCTAssertEqual(try XCTUnwrap(Stats.standardDeviation(far)), 6, accuracy: 0.12)
        XCTAssertEqual(try XCTUnwrap(Stats.mean(near)), 0, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(Stats.mean(far)), 0, accuracy: 0.1)
        // Gaussian shape: about 68.3 % within one σ, 95.4 % within two.
        XCTAssertEqual(Double(near.filter { abs($0) < 3 }.count) / Double(near.count), 0.6827, accuracy: 0.01)
        XCTAssertEqual(Double(near.filter { abs($0) < 6 }.count) / Double(near.count), 0.9545, accuracy: 0.005)
    }

    func testConfidenceJitterHasTheConfiguredSpreadAndStaysInRange() throws {
        var config = Runs.short(.typical, seconds: 4)
        config.confidenceJitter = 0.04
        config.occlusionDipDepth = 0
        let run = try Runs.generate(config)
        var deltas: [Double] = []
        for (noisy, clean) in zip(run.track.frames, run.cleanTrack.frames) {
            for joint in [JointName.leftKnee, .leftAnkle, .leftHip, .leftShoulder] {
                let a = try XCTUnwrap(noisy[joint]), b = try XCTUnwrap(clean[joint])
                XCTAssertTrue((0...1).contains(a.confidence))
                deltas.append(a.confidence - b.confidence)
                XCTAssertEqual(a.position, b.position, "no position noise configured")
            }
        }
        XCTAssertEqual(try XCTUnwrap(Stats.standardDeviation(deltas)), 0.04, accuracy: 0.002)
        XCTAssertEqual(try XCTUnwrap(Stats.mean(deltas)), 0, accuracy: 0.002)
    }

    func testJointAndFrameDropoutRatesMatchTheConfiguredProbabilities() throws {
        var config = SyntheticRunnerConfig()
        config.jointDropoutProbability = 0.05
        config.frameDropoutProbability = 0.10
        let run = try Runs.generate(config)
        let total = Double(config.frameCount)
        let delivered = Double(run.track.frames.count)
        XCTAssertEqual(run.cleanTrack.frames.count, config.frameCount, "the clean track keeps every frame")
        XCTAssertEqual(1 - delivered / total, 0.10, accuracy: 0.02, "frame dropout (n = 2400, σ ≈ 0.006)")
        let jointSlots = delivered * 25
        let present = Double(run.track.frames.map(\.joints.count).reduce(0, +))
        XCTAssertEqual(1 - present / jointSlots, 0.05, accuracy: 0.004, "joint dropout (n ≈ 54 000, σ ≈ 0.001)")
        // Dropped frames are gone from the track but keep their original indices around them.
        XCTAssertEqual(run.track.frames.map(\.index), run.track.frames.map(\.index).sorted())
        XCTAssertEqual(Set(run.track.frames.map(\.index)).count, run.track.frames.count)
        XCTAssertTrue(Set(run.track.frames.map(\.index)).isSubset(of: Set(run.cleanTrack.frames.map(\.index))))
        // Surviving keypoints are untouched (no noise configured).
        let cleanByIndex = Dictionary(uniqueKeysWithValues: run.cleanTrack.frames.map { ($0.index, $0) })
        for frame in run.track.frames.prefix(200) {
            for (joint, keypoint) in frame.joints {
                XCTAssertEqual(keypoint, cleanByIndex[frame.index]?[joint])
            }
        }
        // Passes and events index the DELIVERED track.
        XCTAssertEqual(run.truth.passes.first?.lastFrameIndex, run.track.frames.count - 1)
        for event in run.truth.events {
            XCTAssertLessThan(abs(run.track.frames[event.frameIndex].timestamp - event.time), 0.06)
        }
    }

    func testFootKeypointsCanBeLeftOut() throws {
        var config = Runs.short(.typical, seconds: 1)
        XCTAssertTrue(try Runs.generate(config).track.hasFootKeypoints)
        XCTAssertEqual(try Runs.generate(config).track.frames.first?.joints.count, 25)
        config.includeFootKeypoints = false
        let run = try Runs.generate(config)
        XCTAssertFalse(run.track.hasFootKeypoints)
        XCTAssertFalse(run.cleanTrack.hasFootKeypoints)
        XCTAssertTrue(run.track.frames.allSatisfy { frame in frame.joints.keys.allSatisfy { !$0.isFootModelJoint } })
        XCTAssertEqual(run.track.frames.first?.joints.count, 19, "the 19 Vision joints")
        XCTAssertNil(run.standingCalibration.standingFootAngleLeftDegrees, "no foot keypoints → no standing foot angle")
        XCTAssertNotNil(run.truth.values[.footStrikeAngle], "the truth still knows how the foot lands")
    }

    // MARK: Determinism

    /// Guarantee: "determinism (same seed → identical output, different seed → different noise)".
    func testSameSeedGivesIdenticalRunsAndADifferentSeedOnlyChangesTheNoise() throws {
        var config = Runs.short(.noisy, seconds: 2)
        config.seed = 7
        let first = try Runs.generate(config)
        let second = try Runs.generate(config)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.capture.id, second.capture.id, "even the capture identifier is derived from the seed")

        config.seed = 8
        let other = try Runs.generate(config)
        XCTAssertNotEqual(other.track, first.track)
        XCTAssertNotEqual(other.standingFrames, first.standingFrames)
        XCTAssertNotEqual(other.capture.id, first.capture.id)
        XCTAssertEqual(other.cleanTrack, first.cleanTrack, "the motion has no randomness")
        XCTAssertEqual(other.truth.values, first.truth.values)
        XCTAssertEqual(other.truth.events.map(\.time), first.truth.events.map(\.time))
        XCTAssertEqual(other.standingCalibration, first.standingCalibration)
    }

    func testEncodedRunIsByteIdenticalAcrossGenerations() throws {
        let config = Runs.short(.noisy, seconds: 1, fps: 60)
        let a = try SyntheticClipFile(run: Runs.generate(config)).encoded()
        let b = try SyntheticClipFile(run: Runs.generate(config)).encoded()
        XCTAssertEqual(a, b)
    }

    // MARK: Performance

    /// Guarantee: "generating 10 s at 240 fps must take well under a second" (measured in a debug build).
    ///
    /// A timing assertion depends on the clock and on what else the machine is doing, which contract A.8 rules
    /// out for the regular suite ("no sleeps, no wall-clock"). It therefore runs on request only:
    /// `FORMLINE_TIMING_TESTS=1 swift test --filter SyntheticDetectorTests/testTenSecondsAt240FPSGeneratesInWellUnderASecond`.
    func testTenSecondsAt240FPSGeneratesInWellUnderASecond() throws {
        guard ProcessInfo.processInfo.environment["FORMLINE_TIMING_TESTS"] == "1" else {
            throw XCTSkip("set FORMLINE_TIMING_TESTS=1 to measure generation time")
        }
        var config = SyntheticRunnerConfig.noisy
        config.durationSeconds = 10
        config.fps = 240
        _ = try Runs.generate(Runs.short(config, seconds: 0.5))        // warm up
        var best = Double.infinity
        for _ in 0..<3 {
            let start = Date()
            let run = try SyntheticRunner(config: config).generate()
            best = min(best, Date().timeIntervalSince(start))
            XCTAssertEqual(run.cleanTrack.frames.count, 2400)
        }
        XCTAssertLessThan(best, 1.0, "10 s at 240 fps took \(best) s")
    }
}
