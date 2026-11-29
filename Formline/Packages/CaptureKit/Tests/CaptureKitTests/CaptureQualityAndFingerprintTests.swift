import Core
import TestSupport
import XCTest
@testable import CaptureKit

final class CaptureQualityScorerTests: XCTestCase {
    private let scorer = CaptureQualityScorer()

    private func quality(yaw: Double? = 0, fps: Double = 240, share: Double? = 0.55, steadiness: Double? = 1) -> CaptureQuality {
        let estimate = yaw.map { PerpendicularityEstimate(yawDegrees: $0, score: PerpendicularityEstimator.score(forYawDegrees: $0), frameCount: 1) }
        return scorer.quality(for: CaptureQualityScorer.Input(perpendicularity: estimate, nominalFPS: fps, runnerHeightShare: share, steadiness: steadiness))
    }

    func testNamedConstants() {
        XCTAssertEqual(CaptureQualityScorer.runnerShareForFullSize, 0.30)
        XCTAssertEqual(CaptureQualityScorer.unknownTermValue, 0.5)
    }

    /// Spec §4.7 (c): "the capture quality score (perpendicularity, fps tier, runner size in frame, steadiness)".
    func testIdealCaptureScoresOneOnEveryTerm() {
        let ideal = quality()
        XCTAssertEqual(ideal, CaptureQuality(perpendicularity: 1, frameRate: 1, runnerSize: 1, steadiness: 1))
        XCTAssertEqual(ideal.score, 1, accuracy: 1e-12)
    }

    /// Frame-rate term from the tier: 240 → 1.0, 120 → 0.85, 60 → 0.6, below → 0.3 (Core).
    func testFrameRateTermFollowsTheTier() {
        XCTAssertEqual(quality(fps: 240).frameRate, 1.0)
        XCTAssertEqual(quality(fps: 119.88).frameRate, 0.85)
        XCTAssertEqual(quality(fps: 60).frameRate, 0.6)
        XCTAssertEqual(quality(fps: 30).frameRate, 0.3)
    }

    func testPerpendicularityTermIsTheEstimatesScore() {
        XCTAssertEqual(quality(yaw: 15).perpendicularity, 0.5, accuracy: 1e-12)
        XCTAssertEqual(quality(yaw: 45).perpendicularity, 0)
    }

    /// Runner-size term: min(1, share / 0.30).
    func testRunnerSizeTerm() {
        XCTAssertEqual(quality(share: 0.30).runnerSize, 1, accuracy: 1e-12)
        XCTAssertEqual(quality(share: 0.80).runnerSize, 1)
        XCTAssertEqual(quality(share: 0.15).runnerSize, 0.5, accuracy: 1e-12)
        XCTAssertEqual(quality(share: 0).runnerSize, 0)
        XCTAssertEqual(CaptureQualityScorer.runnerSizeTerm(forHeightShare: .nan), 0)
    }

    func testSteadinessIsClamped() {
        XCTAssertEqual(quality(steadiness: 0.8).steadiness, 0.8)
        XCTAssertEqual(quality(steadiness: 1.4).steadiness, 1)
        XCTAssertEqual(quality(steadiness: -1).steadiness, 0)
    }

    /// What was not measured is not assumed perfect: it scores 0.5.
    func testUnmeasuredTermsGetTheUnknownValue() {
        let unknown = quality(yaw: nil, share: nil, steadiness: nil)
        XCTAssertEqual(unknown.perpendicularity, 0.5)
        XCTAssertEqual(unknown.runnerSize, 0.5)
        XCTAssertEqual(unknown.steadiness, 0.5)
        XCTAssertEqual(unknown.frameRate, 1)
        XCTAssertLessThan(unknown.score, quality().score)
    }

    /// The scorer reproduces the quality the synthetic generator attaches to its clips, from measurements alone.
    func testMatchesTheSyntheticCaptureQuality() throws {
        for (yaw, fps, environment) in [(0.0, 240.0, CaptureEnvironment.treadmill), (12, 120, .treadmill), (6, 60, .outdoor)] {
            var config = SyntheticRunnerConfig.yawed(degrees: yaw)
            config.fps = fps
            config.environment = environment
            config.durationSeconds = 1
            let run = try SyntheticRunner(config: config).generate()
            let pose = StandingCalibrator.medianPose(of: run.standingFrames, minimumConfidence: 0.3)
            let framing = RunnerFraming.measure(pose: pose, frameSize: run.track.imageSize, gravityDown: run.capture.gravityDown, minimumConfidence: 0.3)
            let measured = scorer.quality(for: CaptureQualityScorer.Input(
                perpendicularity: PerpendicularityEstimator().estimate(pose: pose, gravityDown: run.capture.gravityDown),
                nominalFPS: fps, runnerHeightShare: framing.heightShareOfFrame, steadiness: 1))
            let expected = run.capture.quality
            XCTAssertEqual(measured.perpendicularity, expected.perpendicularity, accuracy: 1e-8)
            XCTAssertEqual(measured.frameRate, expected.frameRate)
            // The nose sits 0.055 H ahead of the ankles, so the vertical extent reads 0.2 % short of full height.
            XCTAssertEqual(measured.runnerSize, expected.runnerSize, accuracy: 0.01)
            XCTAssertEqual(measured.steadiness, expected.steadiness)
        }
    }
}

final class CaptureFingerprintBuilderTests: XCTestCase {
    private let builder = CaptureFingerprintBuilder()
    private let frame = TestFigure.frame

    private func input(pose: PoseFrame?, _ change: (inout CaptureFingerprintBuilder.Input) -> Void = { _ in }) -> CaptureFingerprintBuilder.Input {
        var input = CaptureFingerprintBuilder.Input(view: .side, environment: .treadmill, nominalFPS: 240, referencePose: pose, frameSize: frame,
                                                    motion: .level(), fieldOfViewDegrees: 70, runnerHeightCm: 175, deviceModel: "iPhone17,1")
        change(&input)
        return input
    }

    func testFingerprintOfAGoodCapture() {
        // 1.75 m tall and 594 px high with a 70° lens: focal 1371 px, distance 4.04 m → the 4.0 m bucket.
        let fingerprint = builder.fingerprint(for: input(pose: TestFigure.standing(bodyHeight: 594)))
        XCTAssertEqual(fingerprint, CaptureFingerprint(view: .side, environment: .treadmill, fpsTier: .fps240, nearSide: .right, isImported: false,
                                                       distanceBucketMeters: 4.0, lensHeightBucket: 0, deviceModel: "iPhone17,1"))
    }

    /// "Camera-to-runner distance bucket in metres (rounded to 0.5)".
    func testDistanceIsRoundedToHalfMetres() {
        XCTAssertEqual(CaptureFingerprintBuilder.distanceBucketWidthMeters, 0.5)
        XCTAssertEqual(CaptureFingerprintBuilder.distanceBucket(forMeters: 4.04), 4.0)
        XCTAssertEqual(CaptureFingerprintBuilder.distanceBucket(forMeters: 4.26), 4.5)
        XCTAssertEqual(CaptureFingerprintBuilder.distanceBucket(forMeters: 2.74), 2.5)
        XCTAssertEqual(CaptureFingerprintBuilder.distanceBucket(forMeters: 2.76), 3.0)
        // Half the size in the picture is twice as far away.
        XCTAssertEqual(builder.fingerprint(for: input(pose: TestFigure.standing(bodyHeight: 297))).distanceBucketMeters, 8.0)
    }

    func testWhatIsNotKnownIsLeftOut() {
        let noLens = builder.fingerprint(for: input(pose: TestFigure.standing(bodyHeight: 594)) { $0.fieldOfViewDegrees = nil })
        XCTAssertNil(noLens.distanceBucketMeters)
        XCTAssertEqual(noLens.lensHeightBucket, 0, "a level phone needs no field of view for the lens height")
        let noHeight = builder.fingerprint(for: input(pose: TestFigure.standing(bodyHeight: 594)) { $0.runnerHeightCm = nil })
        XCTAssertNil(noHeight.distanceBucketMeters)
        let nobody = builder.fingerprint(for: input(pose: nil))
        XCTAssertNil(nobody.nearSide)
        XCTAssertNil(nobody.distanceBucketMeters)
        XCTAssertNil(nobody.lensHeightBucket)
        let noMotion = builder.fingerprint(for: input(pose: TestFigure.standing(bodyHeight: 594)) { $0.motion = nil })
        XCTAssertNil(noMotion.lensHeightBucket)
    }

    /// "Lens height bucket: 0 = hip height (ideal), ±1 = noticeably low/high."
    func testLensHeightBuckets() {
        func figure(hipBelowCentre share: Double) -> PoseFrame {
            TestFigure.standing(bodyHeight: 594, hip: Vector2(x: 960, y: 540 + share * 594))
        }
        XCTAssertEqual(builder.fingerprint(for: input(pose: figure(hipBelowCentre: 0.1))).lensHeightBucket, 0)
        XCTAssertEqual(builder.fingerprint(for: input(pose: figure(hipBelowCentre: 0.2))).lensHeightBucket, 1, "hips below the centre line: lens high")
        XCTAssertEqual(builder.fingerprint(for: input(pose: figure(hipBelowCentre: -0.2))).lensHeightBucket, -1)
        XCTAssertEqual(builder.lensHeightBucket(forOffsetShare: 0.12), 0)
        XCTAssertEqual(builder.lensHeightBucket(forOffsetShare: -0.121), -1)
    }

    /// A runner facing image-right shows their right side (the same rule as `RunPass`).
    func testNearSideFromTheWayTheRunnerFaces() throws {
        XCTAssertEqual(CaptureFingerprintBuilder.nearSide(of: TestFigure.standing(bodyHeight: 594, facingRight: true), gravityDown: .imageDown), .right)
        XCTAssertEqual(CaptureFingerprintBuilder.nearSide(of: TestFigure.standing(bodyHeight: 594, facingRight: false), gravityDown: .imageDown), .left)
        // Agrees with the synthetic runner on both treadmill orientations.
        for side in BodySide.allCases {
            var config = SyntheticRunnerConfig.typical
            config.durationSeconds = 1
            config.treadmillNearSide = side
            let run = try SyntheticRunner(config: config).generate()
            XCTAssertEqual(CaptureFingerprintBuilder.nearSide(of: try XCTUnwrap(run.standingFrames.first), gravityDown: .imageDown), side)
            XCTAssertEqual(run.capture.fingerprint.nearSide, side)
        }
    }

    func testNearSideFallsBackToTheMoreConfidentLegAndIsNilWhenNothingTells() {
        var pose = TestFigure.standing(bodyHeight: 594)
        for joint in [JointName.nose, .leftEye, .rightEye, .leftEar, .rightEar] { pose.joints[joint] = nil }
        XCTAssertNil(CaptureFingerprintBuilder.nearSide(of: pose, gravityDown: .imageDown), "both legs equally confident")
        for joint in [JointName.rightHip, .rightKnee, .rightAnkle] { pose.joints[joint]?.confidence = 0.6 }
        XCTAssertEqual(CaptureFingerprintBuilder.nearSide(of: pose, gravityDown: .imageDown), .left)
    }

    func testRearViewHasNoNearSideAndTiersFollowTheFrameRate() {
        let rear = builder.fingerprint(for: input(pose: TestFigure.standing(bodyHeight: 594)) { $0.view = .rear })
        XCTAssertNil(rear.nearSide)
        XCTAssertEqual(builder.fingerprint(for: input(pose: nil) { $0.nominalFPS = 59.94 }).fpsTier, .fps60)
        XCTAssertEqual(builder.fingerprint(for: input(pose: nil) { $0.isImported = true }).isImported, true)
    }
}

final class ImportedClipInspectorTests: XCTestCase {
    private let clock = ManualDateProvider(Date(timeIntervalSince1970: 1_800_000_000))

    private func makeRun(_ change: (inout SyntheticRunnerConfig) -> Void = { _ in }) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.typical
        config.durationSeconds = 3
        change(&config)
        return try SyntheticRunner(config: config).generate()
    }

    /// Task rule: "metadata for a clip from the photo library: isImported = true, gravity unknown, quality
    /// estimated from the poses".
    func testImportedTreadmillClip() throws {
        let synthetic = try makeRun { $0.fps = 120 }
        let description = FrameSourceDescription(nominalFPS: 120, size: synthetic.track.imageSize, durationSeconds: 3, isLive: false)
        let id = Samples.uuid(7)
        let metadata = ImportedClipInspector(clock: clock).metadata(for: ImportedClipInspector.Input(
            id: id, description: description, poses: synthetic.track.frames, environment: .treadmill, treadmillBeltSpeedMetersPerSecond: 3.3))
        XCTAssertEqual(metadata.id, id)
        XCTAssertTrue(metadata.isImported)
        XCTAssertEqual(metadata.gravityDown, .imageDown)
        XCTAssertFalse(metadata.hasMeasuredGravity, "gravity unknown")
        XCTAssertNil(metadata.calibration, "an imported clip has no standing step")
        XCTAssertEqual(metadata.capturedAt, clock.now(), "the import time when the file gives no date")
        XCTAssertEqual(metadata.nominalFPS, 120)
        XCTAssertEqual(metadata.durationSeconds, 3)
        XCTAssertEqual(metadata.resolution, synthetic.track.imageSize)
        XCTAssertEqual(metadata.treadmillBeltSpeedMetersPerSecond, 3.3)
        // Quality from the poses: side-on (within the 0.5° lean effect), 120 fps, runner 55 % of the picture
        // (a little less mid-stride, still well over the 30 % that scores 1), steadiness unknown.
        XCTAssertGreaterThan(metadata.quality.perpendicularity, 0.98)
        XCTAssertEqual(metadata.quality.frameRate, 0.85)
        XCTAssertEqual(metadata.quality.runnerSize, 1)
        XCTAssertEqual(metadata.quality.steadiness, CaptureQualityScorer.unknownTermValue)
        XCTAssertEqual(metadata.fingerprint, CaptureFingerprint(view: .side, environment: .treadmill, fpsTier: .fps120, nearSide: .right, isImported: true))
    }

    func testAYawedImportScoresLowerOnPerpendicularity() throws {
        let synthetic = try makeRun { $0.cameraYawDegrees = 15 }
        let description = FrameSourceDescription(nominalFPS: 240, size: synthetic.track.imageSize, durationSeconds: 3, isLive: false)
        let metadata = ImportedClipInspector(clock: clock).metadata(for: ImportedClipInspector.Input(
            description: description, poses: synthetic.track.frames, environment: .treadmill, recordedAt: Samples.referenceDate))
        XCTAssertEqual(metadata.quality.perpendicularity, 0.5, accuracy: 0.03)
        XCTAssertEqual(metadata.capturedAt, Samples.referenceDate, "the file's own date wins")
        XCTAssertNil(metadata.treadmillBeltSpeedMetersPerSecond)
    }

    /// An out-and-back clip shows both sides, so no single near side is claimed.
    func testOutAndBackImportHasNoSingleNearSideAndOutdoorIgnoresBeltSpeed() throws {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = 60
        config.durationSeconds = 8.5
        let synthetic = try SyntheticRunner(config: config).generate()
        XCTAssertEqual(synthetic.truth.passes.count, 2)
        let description = FrameSourceDescription(nominalFPS: 60, size: synthetic.track.imageSize, durationSeconds: nil, isLive: false)
        let metadata = ImportedClipInspector(clock: clock).metadata(for: ImportedClipInspector.Input(
            description: description, poses: synthetic.track.frames, environment: .outdoor, treadmillBeltSpeedMetersPerSecond: 3))
        XCTAssertNil(metadata.fingerprint.nearSide)
        XCTAssertNil(metadata.treadmillBeltSpeedMetersPerSecond)
        let first = try XCTUnwrap(synthetic.track.frames.first)
        let last = try XCTUnwrap(synthetic.track.frames.last)
        XCTAssertEqual(metadata.durationSeconds, last.timestamp - first.timestamp + 1.0 / 60, accuracy: 1e-9, "no duration given: the span of the poses")
        // 31 % of the picture height scores 1; mid-stride the runner reads a little shorter.
        XCTAssertGreaterThan(metadata.quality.runnerSize, 0.9)
        // A single pass names its side.
        let onePass = Array(synthetic.track.frames[synthetic.truth.passes[1].firstFrameIndex...synthetic.truth.passes[1].lastFrameIndex])
        let single = ImportedClipInspector(clock: clock).metadata(for: ImportedClipInspector.Input(description: description, poses: onePass, environment: .outdoor))
        XCTAssertEqual(single.fingerprint.nearSide, .left)
    }

    func testAnImportWithNoPosesClaimsNothing() {
        let description = FrameSourceDescription(nominalFPS: 30, size: PixelSize(width: 1280, height: 720), durationSeconds: 4, isLive: false)
        let metadata = ImportedClipInspector(clock: clock).metadata(for: ImportedClipInspector.Input(description: description, poses: [], environment: .outdoor))
        XCTAssertEqual(metadata.quality, CaptureQuality(perpendicularity: 0.5, frameRate: 0.3, runnerSize: 0.5, steadiness: 0.5))
        XCTAssertNil(metadata.fingerprint.nearSide)
        XCTAssertEqual(metadata.fingerprint.fpsTier, .below60)
        XCTAssertEqual(ImportedClipInspector.nearSideAgreementShare, 0.9)
    }
}
