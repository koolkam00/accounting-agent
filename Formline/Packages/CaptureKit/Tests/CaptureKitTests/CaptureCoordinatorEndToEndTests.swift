import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// END-TO-END: SyntheticFrameSource + SyntheticPoseProvider + simulated motion, recorder and speech, driven by
/// `CaptureCoordinator` from setup through calibration, arming and recording to a clip that replays.
final class CaptureCoordinatorEndToEndTests: XCTestCase {
    private var scratch: TemporaryDirectory?
    private let clock = ManualDateProvider(Date(timeIntervalSince1970: 1_790_000_000))

    override func setUpWithError() throws {
        scratch = try TemporaryDirectory()
    }

    override func tearDown() {
        scratch?.remove()
        scratch = nil
    }

    private struct Rig {
        var coordinator: CaptureCoordinator
        var motion: FixedMotionSource
        var recorder: SyntheticClipRecorder
        var speech: SilentSpeechGuide
        var request: CaptureRequest
    }

    private func rig(scene: LiveScene, flow: CaptureFlowConfiguration, beltSpeed: Double? = nil, heightCm: Double? = 175,
                     poseProvider: SyntheticPoseProvider = SyntheticPoseProvider(), footProvider: (any FootKeypointProvider)? = nil) throws -> Rig {
        let motion = FixedMotionSource()
        let recorder = SyntheticClipRecorder()
        let speech = SilentSpeechGuide()
        let request = CaptureRequest(
            clipID: Samples.uuid(42), flow: flow, profile: RunnerProfile(heightCm: heightCm), treadmillBeltSpeedMetersPerSecond: beltSpeed,
            outputURL: try XCTUnwrap(scratch).file("capture.\(PoseClipFile.fileExtension)"), orientation: .landscapeRight,
            fatigueState: .fresh, shoeID: Samples.uuid(9), deviceModel: "Simulator")
        let dependencies = CaptureCoordinator.Dependencies(
            frameSource: scene.source, poseProvider: poseProvider, motion: motion, recorder: recorder, speech: speech,
            conditions: FixedCameraConditions(), clock: clock, footProvider: footProvider)
        return Rig(coordinator: CaptureCoordinator(request: request, dependencies: dependencies), motion: motion, recorder: recorder,
                   speech: speech, request: request)
    }

    private func drain(_ coordinator: CaptureCoordinator) async -> [CaptureSnapshot] {
        var snapshots: [CaptureSnapshot] = []
        for await snapshot in coordinator.snapshots { snapshots.append(snapshot) }
        return snapshots
    }

    /// Consecutive duplicates removed.
    private func states(of snapshots: [CaptureSnapshot]) -> [CaptureFlowState] {
        var result: [CaptureFlowState] = []
        for snapshot in snapshots where result.last != snapshot.state { result.append(snapshot.state) }
        return result
    }

    // MARK: Treadmill

    /// The whole capture on a treadmill at 240 fps with the default 10 s target:
    /// setup → checking → calibrating → armed → recording → reviewing, ending with a clip that replays.
    func testTreadmillCaptureFromSetupToAClipThatReplays() async throws {
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.durationSeconds = 12
        let run = try SyntheticRunner(config: config).generate()
        let scene = LiveScene(run: run, standingSeconds: 2.5)
        let rig = try rig(scene: scene, flow: CaptureFlowConfiguration(environment: .treadmill, armedCountdownSeconds: 2), beltSpeed: 3.3,
                          footProvider: SyntheticFootKeypointProvider())

        let outcome = await rig.coordinator.run()
        let snapshots = await drain(rig.coordinator)
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")

        // 1. The states, in order, and what each snapshot carried.
        XCTAssertEqual(states(of: snapshots), [.checking, .calibrating, .armed, .recording, .reviewing])
        let finalState = await rig.coordinator.state
        XCTAssertEqual(finalState, .reviewing)
        let lastSnapshot = await rig.coordinator.snapshot
        XCTAssertEqual(snapshots.last, lastSnapshot)
        let checking = try XCTUnwrap(snapshots.first)
        XCTAssertEqual(checking.state, .checking)
        XCTAssertEqual(checking.checks, [], "the first frame has not been looked at yet")
        let firstEvaluated = try XCTUnwrap(snapshots.dropFirst().first)
        XCTAssertEqual(firstEvaluated.checks.map(\.id), LiveCheckID.allCases)
        XCTAssertTrue(firstEvaluated.checks.allSatisfy { $0.state == .pass }, "\(firstEvaluated.checks.filter { $0.state != .pass })")
        XCTAssertTrue(firstEvaluated.readiness.isPassingNow)
        XCTAssertFalse(firstEvaluated.readiness.isReady, "readiness is debounced")
        let calibrating = snapshots.filter { $0.state == .calibrating }
        XCTAssertEqual(calibrating.count, 14, "fifteen poses at 15 per second cover the second; the fifteenth completes it")
        XCTAssertEqual(calibrating.compactMap(\.calibrationProgress), calibrating.compactMap(\.calibrationProgress).sorted(), "progress only rises")
        let armed = snapshots.filter { $0.state == .armed }
        XCTAssertEqual(armed.first?.countdownSeconds, 2)
        XCTAssertEqual(Set(armed.compactMap(\.countdownSeconds)), [2, 1])
        let recording = snapshots.filter { $0.state == .recording }
        XCTAssertEqual(recording.first?.elapsedSeconds, 0)
        XCTAssertEqual(recording.map(\.elapsedSeconds), recording.map(\.elapsedSeconds).sorted())
        XCTAssertEqual(try XCTUnwrap(snapshots.last).elapsedSeconds, 10, accuracy: 1e-6)

        // 2. The clip: 10 s, 2400 frames, stopped by itself.
        XCTAssertEqual(clip.stopReason, .targetDurationReached, "treadmill: stops after the target duration (default 10 s)")
        XCTAssertEqual(clip.frameCount, 2400)
        XCTAssertEqual(clip.droppedFrameCount, 0)
        XCTAssertEqual(clip.clipURL, rig.request.outputURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: clip.clipURL.path))

        // 3. The metadata.
        let metadata = clip.metadata
        XCTAssertEqual(metadata.id, Samples.uuid(42))
        XCTAssertEqual(metadata.capturedAt, clock.now())
        XCTAssertEqual(metadata.view, .side)
        XCTAssertEqual(metadata.environment, .treadmill)
        XCTAssertEqual(metadata.nominalFPS, 240)
        XCTAssertEqual(metadata.resolution, run.track.imageSize)
        XCTAssertEqual(metadata.durationSeconds, 10, accuracy: 1e-6)
        XCTAssertFalse(metadata.isImported)
        XCTAssertEqual(metadata.treadmillBeltSpeedMetersPerSecond, 3.3)
        XCTAssertEqual(metadata.gravityDown, .imageDown)
        XCTAssertTrue(metadata.hasMeasuredGravity)
        XCTAssertEqual(metadata.fatigueState, .fresh)
        XCTAssertEqual(metadata.shoeID, Samples.uuid(9))
        // The standing calibration is the synthetic one (noise-free frames: to 1e-9 px).
        let calibration = try XCTUnwrap(metadata.calibration)
        XCTAssertEqual(calibration.ankleToNosePixels, run.standingCalibration.ankleToNosePixels, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(calibration.legLengthPixels), try XCTUnwrap(run.standingCalibration.legLengthPixels), accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(calibration.standingFootAngleRightDegrees), 0, accuracy: 1e-9, "heel and toe from the foot provider")
        XCTAssertEqual(try XCTUnwrap(calibration.standingFootAngleLeftDegrees), 0, accuracy: 1e-9)
        // Capture quality as the generator states it: square-on, 240 fps, big enough, steady.
        XCTAssertEqual(metadata.quality.perpendicularity, run.capture.quality.perpendicularity, accuracy: 1e-9)
        XCTAssertEqual(metadata.quality.frameRate, 1)
        XCTAssertEqual(metadata.quality.runnerSize, 1)
        XCTAssertEqual(metadata.quality.steadiness, 1)
        // 594 px tall at 1.75 m through a 70° lens is 4.04 m away; the hips sit 3 % of body height above the centre line.
        XCTAssertEqual(metadata.fingerprint, CaptureFingerprint(view: .side, environment: .treadmill, fpsTier: .fps240, nearSide: .right,
                                                                isImported: false, distanceBucketMeters: 4.0, lensHeightBucket: 0, deviceModel: "Simulator"))

        // 4. The clip replays, and it is exactly the stretch of the run that was filmed.
        let replay = try SyntheticClipFrameSource(url: clip.clipURL)
        let replayDescription = try await replay.describe()
        XCTAssertEqual(replayDescription.nominalFPS, 240)
        XCTAssertEqual(replayDescription.size, run.track.imageSize)
        XCTAssertEqual(replayDescription.isLive, false)
        var replayed: [PoseFrame] = []
        let provider = SyntheticPoseProvider(includesFootJoints: true)
        for try await frame in replay.frames() {
            replayed.append(contentsOf: try await provider.poses(in: frame))
        }
        XCTAssertEqual(replayed.count, 2400)
        XCTAssertEqual(replayed.map(\.index), Array(0..<2400))
        XCTAssertEqual(try XCTUnwrap(replayed.first).timestamp, 0)
        XCTAssertEqual(try XCTUnwrap(replayed.last).timestamp, 2399.0 / 240, accuracy: 1e-9)
        // Live pose runs on every 16th frame (15 per second). Ready on the 13th look (0.8 s ≥ the 0.75 s hold),
        // calibrated 14 looks later (15 poses cover the second): armed on live frame 26 · 16. The 2 s countdown
        // is 480 frames, and the frame on which it runs out is the first one recorded.
        let firstRecordedLiveIndex = 26 * 16 + 2 * 240
        let offsetIntoRun = firstRecordedLiveIndex - scene.standingFrameCount
        XCTAssertGreaterThan(offsetIntoRun, 0, "recording started after the runner began to run")
        for (position, pose) in replayed.enumerated() where position % 97 == 0 || position == 2399 {
            XCTAssertEqual(pose.joints, run.track.frames[offsetIntoRun + position].joints, "frame \(position)")
        }

        // 5. What was said, in order.
        let spoken = await rig.speech.spokenTexts
        XCTAssertEqual(spoken, [
            "Prop the phone at hip height, side-on to where you will run, then step into the picture.",
            "Good. Stand still and face the way you will run.",
            "Got it. Start the belt and settle into your pace. Recording starts in 2 seconds.",
            "Recording.",
            "Done. You can slow down.",
        ])

        // 6. The ports were used as intended.
        let motionCounts = await (rig.motion.startCount, rig.motion.stopCount, rig.motion.orientation)
        XCTAssertEqual(motionCounts.0, 1)
        XCTAssertEqual(motionCounts.1, 1)
        XCTAssertEqual(motionCounts.2, .landscapeRight)
        let finished = await rig.recorder.finishedClips
        XCTAssertEqual(finished.map(\.url), [clip.clipURL])

        // A coordinator films one clip: running it again returns the same outcome.
        let again = await rig.coordinator.run()
        XCTAssertEqual(again, outcome)
    }

    /// The same capture with a realistic detector (keypoint noise, jitter, dropouts) and a slightly rolled phone.
    func testTreadmillCaptureWithANoisyDetectorAndARolledPhone() async throws {
        var config = SyntheticRunnerConfig.noisy
        config.fps = 120
        config.durationSeconds = 6
        config.cameraRollDegrees = 2
        let run = try SyntheticRunner(config: config).generate()
        let scene = LiveScene(run: run, standingSeconds: 3)
        let motion = FixedMotionSource(sample: .held(rollDegrees: 2, steadiness: 0.95))
        let recorder = SyntheticClipRecorder()
        let request = CaptureRequest(flow: CaptureFlowConfiguration(environment: .treadmill, treadmillTargetDurationSeconds: 3, armedCountdownSeconds: 1),
                                     profile: RunnerProfile(heightCm: 175), treadmillBeltSpeedMetersPerSecond: 3.3,
                                     outputURL: try XCTUnwrap(scratch).file("noisy.\(PoseClipFile.fileExtension)"))
        let coordinator = CaptureCoordinator(request: request, dependencies: CaptureCoordinator.Dependencies(
            frameSource: scene.source, poseProvider: SyntheticPoseProvider(), motion: motion, recorder: recorder, speech: SilentSpeechGuide(),
            conditions: FixedCameraConditions(), clock: clock))
        let outcome = await coordinator.run()
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")
        XCTAssertEqual(clip.frameCount, 360)
        XCTAssertEqual(clip.metadata.durationSeconds, 3, accuracy: 1e-6)
        // Gravity is the measured one, not the image axis.
        XCTAssertEqual(clip.metadata.gravityDown.x, run.capture.gravityDown.x, accuracy: 1e-9)
        XCTAssertEqual(clip.metadata.gravityDown.y, run.capture.gravityDown.y, accuracy: 1e-9)
        XCTAssertEqual(clip.metadata.quality.steadiness, 0.95, accuracy: 1e-9)
        XCTAssertGreaterThan(clip.metadata.quality.perpendicularity, 0.95, "noise reads as at most 1.5° of yaw on the median standing pose")
        let calibration = try XCTUnwrap(clip.metadata.calibration)
        // 15 noisy poses instead of 240: tolerance 2 px (0.4 %).
        XCTAssertEqual(calibration.ankleToNosePixels, run.standingCalibration.ankleToNosePixels, accuracy: 2)
        // Dropped frames are simply absent from the recorded track.
        let track = try PoseClipFile.read(from: clip.clipURL).track
        XCTAssertLessThanOrEqual(track.frames.count, 360)
        XCTAssertGreaterThan(track.frames.count, 340)
    }

    // MARK: Outdoor

    /// Outdoors: the runner calibrates standing in the picture, walks out, and runs past twice (out and back).
    /// Task rule: recording stops "after the configured number of passes".
    func testOutdoorCaptureStopsAfterTwoPasses() async throws {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = 60
        config.leadInSeconds = 1
        config.durationSeconds = 10
        let run = try SyntheticRunner(config: config).generate()
        XCTAssertEqual(run.truth.passes.count, 2)
        let scene = LiveScene(run: run, standingSeconds: 2.5)
        let rig = try rig(scene: scene, flow: CaptureFlowConfiguration(environment: .outdoor, armedCountdownSeconds: 1))

        let outcome = await rig.coordinator.run()
        let snapshots = await drain(rig.coordinator)
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")

        XCTAssertEqual(states(of: snapshots), [.checking, .calibrating, .armed, .recording, .reviewing])
        XCTAssertEqual(clip.stopReason, .passesCompleted)
        var passCounts: [Int] = []
        for snapshot in snapshots where passCounts.last != snapshot.passesCompleted { passCounts.append(snapshot.passesCompleted) }
        XCTAssertEqual(passCounts, [0, 1, 2])
        // Stopped soon after the second pass left the picture, well before the 60 s limit and before the scene ends.
        XCTAssertLessThan(clip.metadata.durationSeconds, 10)
        XCTAssertGreaterThan(clip.metadata.durationSeconds, 7)

        XCTAssertEqual(clip.metadata.environment, .outdoor)
        XCTAssertNil(clip.metadata.treadmillBeltSpeedMetersPerSecond)
        // The clip's frame rate is that of the frames that arrived (60), whatever the camera conditions claim (240).
        XCTAssertEqual(clip.metadata.nominalFPS, 60)
        XCTAssertEqual(clip.metadata.fingerprint.fpsTier, .fps60)
        XCTAssertEqual(clip.metadata.quality.frameRate, 0.6)
        XCTAssertEqual(snapshots.last?.checks[.frameRate]?.state, .warn)
        XCTAssertEqual(clip.metadata.fingerprint.nearSide, .right, "calibrated facing the first direction of travel")
        XCTAssertNotNil(clip.metadata.calibration)
        // 31 % of the picture height: full marks for size.
        XCTAssertEqual(clip.metadata.quality.runnerSize, 1)

        // The recorded clip holds both passes with the gap between them, and replays.
        let file = try SyntheticClipFile.read(from: clip.clipURL)
        let indices = file.track.frames.map(\.index)
        let gaps = zip(indices, indices.dropFirst()).filter { $1 - $0 > 1 }
        XCTAssertEqual(gaps.count, 1, "one stretch with nobody in view between the two passes")
        XCTAssertEqual(file.track.frames.count, run.track.frames.count, "every frame of both passes was recorded")
        XCTAssertEqual(file.track.frames.map(\.joints), run.track.frames.map(\.joints))
        XCTAssertNil(clip.metadata.calibration?.standingFootAngleRightDegrees, "no foot provider, no standing foot angle")
        // The replay runs from the first recorded frame to the last one with the runner in it; the 0.4 s of
        // empty picture that ended the second pass was filmed but carries nothing to replay.
        var replayedFrames = 0
        var replayedPoses = 0
        for try await frame in SyntheticClipFrameSource(clip: file).frames() {
            replayedFrames += 1
            if case .syntheticPose(let pose) = frame.payload, !pose.joints.isEmpty { replayedPoses += 1 }
        }
        XCTAssertEqual(replayedPoses, run.track.frames.count)
        XCTAssertEqual(replayedFrames, (indices.last ?? -1) + 1)
        XCTAssertGreaterThan(clip.frameCount, replayedFrames)
        XCTAssertLessThanOrEqual(clip.frameCount - replayedFrames, 30, "at most half a second at 60 fps")

        let spoken = await rig.speech.spokenTexts
        XCTAssertEqual(spoken, [
            "Prop the phone at hip height, side-on to where you will run, then step into the picture.",
            "Good. Stand still and face the way you will run.",
            "Got it. Walk out of the picture, then run past at an easy pace. Recording starts in 1 second.",
            "Recording.",
            "Done. Got your run.",
        ])
    }

    /// Outdoors with nobody ever running past: the time limit ends it as a failure, and nothing is kept.
    func testOutdoorTimeLimitWithNoPassFails() async throws {
        var config = SyntheticRunnerConfig.typical
        config.fps = 60
        config.durationSeconds = 1
        config.environment = .outdoor
        config.passCount = 1
        config.leadInSeconds = 0
        let standingOnly = try SyntheticRunner(config: config).generate()
        // The runner stands for calibration and then never comes back: 8 s of an empty picture.
        var empty = standingOnly
        empty.track.frames = []
        empty.config.durationSeconds = 8
        let scene = LiveScene(run: empty, standingSeconds: 2.5)
        let rig = try rig(scene: scene, flow: CaptureFlowConfiguration(environment: .outdoor, outdoorTimeLimitSeconds: 3, armedCountdownSeconds: 1))
        let outcome = await rig.coordinator.run()
        XCTAssertEqual(outcome, .failed(.noPassRecorded))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rig.request.outputURL.path))
        let discards = await rig.recorder.discardCount
        XCTAssertEqual(discards, 1)
        let spoken = await rig.speech.spokenTexts
        XCTAssertEqual(spoken.last, "I did not see you run past. Let's try again.")
    }
}
