import Core
import XCTest
@testable import TestSupport

/// Treadmill versus outdoor clips, passes, and the camera (scale, yaw, roll).
final class SyntheticEnvironmentTests: XCTestCase {
    // MARK: Treadmill vs outdoor

    /// Guarantee: "treadmill vs outdoor" — on a treadmill the pelvis stays put on screen and the belt carries the
    /// planted foot backward at exactly belt speed; outdoors the pelvis crosses the frame at running speed.
    func testTreadmillPelvisIsStationaryAndPlantedFootMovesBackwardAtBeltSpeed() throws {
        let config = Runs.short(.treadmill(beltSpeed: 3.0))
        let run = try Runs.generate(config)
        let scale = config.resolvedPixelsPerMeter
        XCTAssertEqual(run.capture.environment, .treadmill)
        XCTAssertEqual(run.capture.treadmillBeltSpeedMetersPerSecond, 3.0)
        XCTAssertEqual(run.truth.passes.count, 1, "a treadmill clip is one pass")
        XCTAssertEqual(run.truth.passes[0].firstFrameIndex, 0)
        XCTAssertEqual(run.truth.passes[0].lastFrameIndex, run.track.frames.count - 1)
        XCTAssertEqual(run.track.frames.count, config.frameCount, "every frame has the runner in view")
        let hipX = run.cleanTrack.frames.compactMap { $0.hipMid?.x }
        XCTAssertEqual(try XCTUnwrap(hipX.max()) - (try XCTUnwrap(hipX.min())), 0, accuracy: 1e-9, "pelvis does not move sideways on screen")
        XCTAssertEqual(hipX[0], config.imageSize.width / 2, accuracy: 1e-9, "…and sits at the image centre")

        // The runner faces image-right, so the belt moves towards image-left.
        let model = try Runs.model(config)
        let (contact, _) = try XCTUnwrap(run.truth.stances().first { $0.contact.side == .right })
        let window = (contact.time + 0.005)...(contact.time + model.stance(.right).heelOffTime - 0.005)
        let heel = run.cleanTrack.frames.filter { window.contains($0.timestamp) }.compactMap { frame in frame.position(.rightHeel).map { (frame.timestamp, $0) } }
        XCTAssertGreaterThan(heel.count, 10)
        for (a, b) in zip(heel, heel.dropFirst()) {
            let velocity = (b.1.x - a.1.x) / scale / (b.0 - a.0)
            XCTAssertEqual(velocity, -3.0, accuracy: 1e-6, "planted heel moves backward at belt speed")
            XCTAssertEqual(b.1.y, a.1.y, accuracy: 1e-9)
        }
    }

    func testOutdoorRunnerCrossesTheFrameAtRunningSpeedAndOnlyInViewFramesAreEmitted() throws {
        let config = SyntheticRunnerConfig.outdoorOutAndBack
        let run = try Runs.generate(config)
        let scale = config.resolvedPixelsPerMeter
        XCTAssertEqual(scale, 192, accuracy: 1e-9, "default outdoor frame is 10 m wide")
        XCTAssertNil(run.capture.treadmillBeltSpeedMetersPerSecond)
        XCTAssertEqual(run.truth.passes.count, 2)
        XCTAssertLessThan(run.track.frames.count, config.frameCount, "frames with nobody in view are absent")
        for frame in run.cleanTrack.frames {
            let hip = try XCTUnwrap(frame.hipMid)
            XCTAssertTrue((0...config.imageSize.width).contains(hip.x), "a frame is emitted only while the hip is in the picture")
            for (joint, keypoint) in frame.joints {
                XCTAssertTrue((0...config.imageSize.width).contains(keypoint.x) && (0...config.imageSize.height).contains(keypoint.y),
                              "\(joint.rawValue) outside the picture must not be reported")
            }
        }
        for pass in run.truth.passes {
            let frames = Array(run.track.frames[pass.firstFrameIndex...pass.lastFrameIndex])
            // Consecutive frame indices inside a pass; the hip sweeps from one edge to the other at v.
            XCTAssertEqual(frames.last!.index - frames.first!.index, frames.count - 1)
            let first = try XCTUnwrap(frames.first?.hipMid), last = try XCTUnwrap(frames.last?.hipMid)
            let seconds = frames.last!.timestamp - frames.first!.timestamp
            XCTAssertEqual((last.x - first.x) / scale / seconds, pass.direction.sign * 3.3, accuracy: 1e-6)
            XCTAssertLessThan(min(first.x, last.x), 3, "enters at one edge")
            XCTAssertGreaterThan(max(first.x, last.x), config.imageSize.width - 3, "leaves at the other")
            XCTAssertEqual(seconds, 10 / 3.3, accuracy: 2 / config.fps, "crossing 10 m at 3.3 m/s")
        }
        // The gap between the passes: 1.5 s with no frames.
        let gap = run.track.frames[run.truth.passes[1].firstFrameIndex].timestamp - run.track.frames[run.truth.passes[0].lastFrameIndex].timestamp
        XCTAssertEqual(gap, config.gapSeconds, accuracy: 2 / config.fps)
        XCTAssertEqual(run.track.frames[0].timestamp, config.leadInSeconds, accuracy: 1 / config.fps)
        XCTAssertEqual(try XCTUnwrap(run.truth.values[.speed]), 3.3, accuracy: 1e-9, "S11 overground: hipMid travel ÷ time")
    }

    /// Guarantee: "out-and-back passes alternate near side". Events and steps never span passes.
    func testOutAndBackPassesAlternateDirectionAndNearSide() throws {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.passCount = 3
        config.durationSeconds = 14
        config.fps = 120
        let run = try Runs.generate(config)
        XCTAssertEqual(run.truth.passes.map(\.direction), [.leftToRight, .rightToLeft, .leftToRight])
        XCTAssertEqual(run.truth.passes.map(\.nearSide), [.right, .left, .right], "running towards image-right shows the right side")
        XCTAssertEqual(run.truth.passes.map(\.index), [0, 1, 2])
        XCTAssertEqual(run.capture.fingerprint.nearSide, .right, "the fingerprint records the first pass")
        for (pass, next) in zip(run.truth.passes, run.truth.passes.dropFirst()) {
            XCTAssertEqual(next.firstFrameIndex, pass.lastFrameIndex + 1, "passes tile the delivered track")
        }
        for pass in run.truth.passes {
            let near = try XCTUnwrap(pass.nearSide)
            for frame in run.cleanTrack.frames.filter({ $0.timestamp >= run.track.frames[pass.firstFrameIndex].timestamp && $0.timestamp <= run.track.frames[pass.lastFrameIndex].timestamp }) {
                if let nearHip = frame[.hip(near)], let farHip = frame[.hip(near.opposite)] {
                    XCTAssertGreaterThan(nearHip.confidence, farHip.confidence, "the near side is the confident side")
                }
            }
            // Every event belongs to exactly one pass, and its time lies inside that pass's frames.
            let start = run.track.frames[pass.firstFrameIndex].timestamp, end = run.track.frames[pass.lastFrameIndex].timestamp
            let events = run.truth.events.filter { pass.contains(frameIndex: $0.frameIndex) }
            XCTAssertGreaterThan(events.count, 10)
            XCTAssertTrue(events.allSatisfy { $0.time >= start && $0.time <= end }, "events never fall in the gap between passes")
        }
        XCTAssertEqual(run.truth.passes.map { pass in run.truth.events.filter { pass.contains(frameIndex: $0.frameIndex) }.count }.reduce(0, +), run.truth.events.count)

        // Without alternation every pass runs the same way.
        config.alternatingDirections = false
        config.firstPassDirection = .rightToLeft
        let same = try Runs.generate(config)
        XCTAssertEqual(same.truth.passes.map(\.nearSide), [.left, .left, .left])
    }

    func testTreadmillNearSideDecidesWhichWayTheRunnerFaces() throws {
        var config = Runs.short(.typical, seconds: 2)
        config.treadmillNearSide = .left
        let run = try Runs.generate(config)
        XCTAssertEqual(run.truth.passes.first?.direction, .rightToLeft)
        XCTAssertEqual(run.truth.passes.first?.nearSide, .left)
        XCTAssertEqual(run.capture.fingerprint.nearSide, .left)
        let frame = try XCTUnwrap(run.cleanTrack.frames.first)
        XCTAssertLessThan(try XCTUnwrap(frame.position(.nose)).x, try XCTUnwrap(frame.position(.leftEar)).x, "the nose points image-left")
        XCTAssertEqual(frame.confidence(.leftHip), config.nearConfidence)
        XCTAssertEqual(frame.confidence(.rightHip), config.farConfidence)
    }

    // MARK: Scale

    func testDefaultTreadmillScalePutsTheRunnerAt55PercentOfFrameHeight() throws {
        let config = Runs.short(.typical, seconds: 1)
        let run = try Runs.generate(config)
        XCTAssertEqual(config.resolvedPixelsPerMeter, 0.55 * 1080 / 1.75, accuracy: 1e-9)
        XCTAssertEqual(run.truth.metersPerPixel, 1 / config.resolvedPixelsPerMeter, accuracy: 1e-15)
        var custom = config
        custom.pixelsPerMeter = 250
        XCTAssertEqual(try Runs.generate(custom).truth.metersPerPixel, 0.004, accuracy: 1e-15)
    }

    /// The spec's scale formula ("pixel height = ankle→nose + 0.06 × height") recovers the true scale exactly from
    /// the synthetic standing calibration.
    func testStandingCalibrationReproducesTheTrueScale() throws {
        for preset in [SyntheticRunnerConfig.typical, .outdoorOutAndBack] {
            let config = Runs.short(preset, seconds: 1)
            let run = try Runs.generate(config)
            let calibration = try XCTUnwrap(run.capture.calibration)
            XCTAssertEqual(calibration, run.standingCalibration)
            let height = config.runnerHeightMeters
            XCTAssertEqual(calibration.ankleToNosePixels, 0.94 * height * config.resolvedPixelsPerMeter, accuracy: 1e-9)
            XCTAssertEqual((height - 0.06 * height) / calibration.ankleToNosePixels, run.truth.metersPerPixel, accuracy: 1e-12)
            // Leg pixels: hip→knee + knee→ankle = leg length minus the ankle height.
            XCTAssertEqual(try XCTUnwrap(calibration.legLengthPixels), (0.53 - 0.039) * height * config.resolvedPixelsPerMeter, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(calibration.standingFootAngleLeftDegrees), 0, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(calibration.standingFootAngleRightDegrees), 0, accuracy: 1e-9)
            XCTAssertNil(calibration.standingPelvisAngleDegrees, "rear-view baseline does not exist in a side clip")
        }
    }

    func testStandingFramesShowTheRunnerStillForAboutOneSecond() throws {
        let config = Runs.short(.typical, seconds: 1, fps: 60)
        let run = try Runs.generate(config)
        XCTAssertEqual(run.standingFrames.count, 60)
        XCTAssertEqual(run.standingFrames.map(\.index), Array(0..<60))
        XCTAssertEqual(run.standingFrames.last?.timestamp ?? 0, 59.0 / 60, accuracy: 1e-12)
        let first = try XCTUnwrap(run.standingFrames.first)
        XCTAssertTrue(run.standingFrames.allSatisfy { $0.joints == first.joints }, "no noise configured: every frame is identical")
        // Straight legs, feet flat, hips over ankles, at the image centre.
        XCTAssertEqual(try XCTUnwrap(Angles.flexion(first.position(.rightHip)!, vertex: first.position(.rightKnee)!, first.position(.rightAnkle)!)), 0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(first.hipMid).x, config.imageSize.width / 2, accuracy: 1e-9)
        XCTAssertEqual(first.position(.rightHeel)?.y, first.position(.rightBigToe)?.y)
        XCTAssertEqual(StandingCalibration(ankleToNosePixels: first.position(.nose)!.distance(to: first.position(.rightAnkle)!)).ankleToNosePixels,
                       run.standingCalibration.ankleToNosePixels, accuracy: 1e-9)

        var noisy = config
        noisy.keypointNoisePixels = 2
        let jittered = try Runs.generate(noisy)
        XCTAssertNotEqual(jittered.standingFrames[0].joints, jittered.standingFrames[1].joints, "the standing pose carries detector noise too")
        XCTAssertEqual(jittered.standingCalibration, run.standingCalibration, "the reference calibration is the noise-free one")
        var without = config
        without.includeStandingCalibration = false
        XCTAssertNil(try Runs.generate(without).capture.calibration)
    }

    /// A lifted heel keypoint gives a non-zero standing foot angle; S9 subtracts it, so the strike angle is unchanged.
    func testHeelKeypointLiftGivesAStandingAngleThatS9Subtracts() throws {
        var config = Runs.short(.typical, seconds: 2)
        config.heelKeypointLiftMeters = 0.02
        let run = try Runs.generate(config)
        let expected = -atan(0.02 / (0.152 * 1.75)) * 180 / .pi
        XCTAssertEqual(try XCTUnwrap(run.standingCalibration.standingFootAngleRightDegrees), expected, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(run.standingCalibration.standingFootAngleLeftDegrees), expected, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(run.truth.values[.footStrikeAngle]), 16, accuracy: 1e-6, "strike angle = angle at contact − standing angle")
        // Measured naively from the clip's keypoints at the first near-side contact, the raw angle differs by exactly the standing angle.
        let contact = try XCTUnwrap(run.truth.events(.initialContact, side: .right).first)
        let model = try Runs.model(config)
        let foot = model.leg(.right, at: contact.time).foot
        XCTAssertEqual(GroundTruthDefinitions.footAngleDegrees(heel: foot.heel, bigToe: foot.bigToe), 16 + expected, accuracy: 1e-6)
    }

    // MARK: Yaw and roll

    /// Guarantee: "yaw foreshortens": along-travel distances shrink by cos(yaw); left and right hips and shoulders
    /// separate horizontally by (width × sin(yaw)); vertical distances are untouched.
    func testYawForeshortensAlongTravelAndSeparatesLeftFromRight() throws {
        let yaw = 20.0
        let straight = try Runs.generate(Runs.short(.typical, seconds: 2))
        let turned = try Runs.generate(Runs.short(.yawed(degrees: yaw), seconds: 2))
        let scale = SyntheticRunnerConfig().resolvedPixelsPerMeter
        let cosine = cos(yaw * .pi / 180), sine = sin(yaw * .pi / 180)
        let centre = 960.0
        for (a, b) in zip(straight.cleanTrack.frames, turned.cleanTrack.frames) {
            // Mid-line joints have no depth: their offset from the image centre shrinks by exactly cos(yaw).
            for joint in [JointName.nose, .neck, .root] {
                let p = try XCTUnwrap(a.position(joint)), q = try XCTUnwrap(b.position(joint))
                XCTAssertEqual(q.x - centre, (p.x - centre) * cosine, accuracy: 1e-9)
                XCTAssertEqual(q.y, p.y, accuracy: 1e-9, "heights are not foreshortened")
            }
            // Near (right) joints move towards image-left, far (left) joints towards image-right.
            XCTAssertEqual(try XCTUnwrap(b.position(.leftHip)).x - (try XCTUnwrap(b.position(.rightHip)).x), 0.191 * 1.75 * sine * scale, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(b.position(.leftShoulder)).x - (try XCTUnwrap(b.position(.rightShoulder)).x), 0.259 * 1.75 * sine * scale, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(a.position(.leftHip)).x, try XCTUnwrap(a.position(.rightHip)).x, accuracy: 1e-9, "perpendicular: the hips coincide")
            // Along-travel segment: heel → toe of the near foot keeps its vertical extent and shrinks horizontally.
            let footA = try XCTUnwrap(a.position(.rightAnkle)) - (try XCTUnwrap(a.position(.rightKnee)))
            let footB = try XCTUnwrap(b.position(.rightAnkle)) - (try XCTUnwrap(b.position(.rightKnee)))
            XCTAssertEqual(footB.x, footA.x * cosine, accuracy: 1e-9)
            XCTAssertEqual(footB.y, footA.y, accuracy: 1e-9)
        }
        XCTAssertEqual(turned.capture.quality.perpendicularity, 1 - 20.0 / 30, accuracy: 1e-12)
        XCTAssertEqual(straight.capture.quality.perpendicularity, 1)
        XCTAssertEqual(turned.truth.metersPerPixel, straight.truth.metersPerPixel, "the true scale of the runner's plane is unchanged")
    }

    func testYawSlowsTheOutdoorCrossingOnScreen() throws {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.cameraYawDegrees = 25
        config.passCount = 1
        config.durationSeconds = 5
        let run = try Runs.generate(config)
        let frames = run.cleanTrack.frames
        let seconds = frames.last!.timestamp - frames.first!.timestamp
        // `root` is the pelvis centre; with yaw the two hip joints sit either side of it and one can be just out of frame at an edge.
        let pixels = try XCTUnwrap(frames.last?.position(.root)).x - (try XCTUnwrap(frames.first?.position(.root)).x)
        XCTAssertEqual(pixels / seconds, 3.3 * 192 * cos(25 * Double.pi / 180), accuracy: 1e-6)
    }

    /// Guarantee: "roll rotates gravityDown consistently": the rolled clip is the level clip rotated about the
    /// image centre, and `gravityDown` is image-down rotated by the same angle.
    func testRollRotatesEveryPointAndGravityTogether() throws {
        let roll = 6.0
        let level = try Runs.generate(Runs.short(.typical, seconds: 2))
        var config = Runs.short(.typical, seconds: 2)
        config.cameraRollDegrees = roll
        let rolled = try Runs.generate(config)
        let angle = roll * Double.pi / 180
        XCTAssertEqual(level.capture.gravityDown, .imageDown)
        XCTAssertEqual(rolled.capture.gravityDown.x, -sin(angle), accuracy: 1e-12)
        XCTAssertEqual(rolled.capture.gravityDown.y, cos(angle), accuracy: 1e-12)
        XCTAssertEqual(rolled.capture.gravityDown.length, 1, accuracy: 1e-12)
        XCTAssertTrue(rolled.capture.hasMeasuredGravity)
        let centre = Vector2(x: 960, y: 540)
        for (a, b) in zip(level.cleanTrack.frames, rolled.cleanTrack.frames) {
            for (joint, keypoint) in a.joints {
                let offset = keypoint.position - centre
                let expected = Vector2(x: centre.x + offset.x * cos(angle) - offset.y * sin(angle), y: centre.y + offset.x * sin(angle) + offset.y * cos(angle))
                let actual = try XCTUnwrap(b.position(joint), "\(joint.rawValue)")
                XCTAssertEqual(actual.distance(to: expected), 0, accuracy: 1e-9)
            }
        }
        // Measured against gravity, the rolled clip gives the same angles as the level one (here: trunk lean).
        let frame = try XCTUnwrap(rolled.cleanTrack.frames.first), reference = try XCTUnwrap(level.cleanTrack.frames.first)
        func lean(_ frame: PoseFrame, gravity: Vector2) throws -> Double {
            let forward = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: .leftToRight))
            return try XCTUnwrap(Angles.angleFromVertical(segment: frame.shoulderMid!.position - frame.hipMid!.position, gravityDown: gravity, forward: forward))
        }
        XCTAssertEqual(try lean(frame, gravity: rolled.capture.gravityDown), try lean(reference, gravity: .imageDown), accuracy: 1e-9)
        XCTAssertNotEqual(try lean(frame, gravity: .imageDown), try lean(reference, gravity: .imageDown), accuracy: 1, "ignoring gravity would be wrong by the roll")
        // The standing calibration is roll-independent because it uses distances and gravity-relative angles.
        XCTAssertEqual(rolled.standingCalibration.ankleToNosePixels, level.standingCalibration.ankleToNosePixels, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(rolled.standingCalibration.standingFootAngleRightDegrees), 0, accuracy: 1e-9)
    }

    // MARK: Capture metadata

    func testCaptureMetadataIsConsistentWithTheConfiguration() throws {
        var config = Runs.short(.outdoorOutAndBack, seconds: 9, fps: 120)
        config.imageSize = PixelSize(width: 1280, height: 720)
        let run = try Runs.generate(config)
        let capture = run.capture
        XCTAssertEqual(capture.view, .side)
        XCTAssertEqual(capture.environment, .outdoor)
        XCTAssertEqual(capture.nominalFPS, 120)
        XCTAssertEqual(capture.resolution, config.imageSize)
        XCTAssertEqual(capture.durationSeconds, 9)
        XCTAssertFalse(capture.isImported)
        XCTAssertEqual(capture.capturedAt, SyntheticRunner.referenceCaptureDate)
        XCTAssertEqual(capture.quality.frameRate, CaptureQuality.frameRateTerm(for: .fps120))
        XCTAssertEqual(capture.quality.steadiness, 1)
        XCTAssertEqual(capture.quality.runnerSize, min(1, 1.75 * 128 / 720 / 0.3), accuracy: 1e-12)
        XCTAssertEqual(capture.fingerprint, CaptureFingerprint(view: .side, environment: .outdoor, fpsTier: .fps120, nearSide: .right,
                                                               isImported: false, distanceBucketMeters: nil, lensHeightBucket: 0, deviceModel: "Synthetic"))
        XCTAssertEqual(run.profile, RunnerProfile(heightCm: 175, legLengthCmOverride: nil, displayName: "Synthetic runner"))
        XCTAssertEqual(run.track.imageSize, config.imageSize)
        XCTAssertEqual(run.track.source, .synthetic)
        XCTAssertEqual(run.cleanTrack.fpsTier, .fps120)
        XCTAssertEqual(run.config, config)
    }
}
