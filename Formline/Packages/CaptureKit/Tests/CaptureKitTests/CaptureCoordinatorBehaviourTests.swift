import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// The coordinator off the happy path: cancelling, failing ports, manual control, a disturbed phone.
final class CaptureCoordinatorBehaviourTests: XCTestCase {
    private var scratch: TemporaryDirectory?
    private let clock = ManualDateProvider(Date(timeIntervalSince1970: 1_790_000_000))

    override func setUpWithError() throws {
        scratch = try TemporaryDirectory()
    }

    override func tearDown() {
        scratch?.remove()
        scratch = nil
    }

    /// A short treadmill scene at 60 fps: the runner stands for `standingSeconds`, then runs for 6 s.
    private func scene(standingSeconds: Double = 2.5) throws -> LiveScene {
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = 60
        config.durationSeconds = 6
        return LiveScene(run: try SyntheticRunner(config: config).generate(), standingSeconds: standingSeconds)
    }

    private func request(countdown: TimeInterval = 1, duration: TimeInterval = 2, heightCm: Double? = 175, beltSpeed: Double? = 3.3) throws -> CaptureRequest {
        CaptureRequest(flow: CaptureFlowConfiguration(environment: .treadmill, treadmillTargetDurationSeconds: duration, armedCountdownSeconds: countdown),
                       profile: RunnerProfile(heightCm: heightCm), treadmillBeltSpeedMetersPerSecond: beltSpeed,
                       outputURL: try XCTUnwrap(scratch).file("clip.\(PoseClipFile.fileExtension)"))
    }

    private func coordinator(source: any FrameSource, request: CaptureRequest, motion: any MotionSource = FixedMotionSource(),
                             recorder: any ClipRecorder = SyntheticClipRecorder(), speech: SilentSpeechGuide = SilentSpeechGuide(),
                             poseProvider: SyntheticPoseProvider = SyntheticPoseProvider(),
                             conditions: CameraConditions = .ideal) -> CaptureCoordinator {
        CaptureCoordinator(request: request, dependencies: CaptureCoordinator.Dependencies(
            frameSource: source, poseProvider: poseProvider, motion: motion, recorder: recorder, speech: speech,
            conditions: FixedCameraConditions(conditions), clock: clock))
    }

    private func states(of coordinator: CaptureCoordinator) async -> [CaptureFlowState] {
        var result: [CaptureFlowState] = []
        for await snapshot in coordinator.snapshots where result.last != snapshot.state { result.append(snapshot.state) }
        return result
    }

    // MARK: Cancelling

    func testCancelBeforeTheCaptureStarts() async throws {
        let motion = FixedMotionSource()
        let coordinator = coordinator(source: try scene().source, request: try request(), motion: motion)
        await coordinator.cancel()
        let outcome = await coordinator.run()
        XCTAssertEqual(outcome, .cancelled)
        let visited = await states(of: coordinator)
        XCTAssertEqual(visited, [.cancelled])
        let starts = await motion.startCount
        XCTAssertEqual(starts, 0, "the sensors were never started")
    }

    /// Cancel at an exact moment of each active state; the clip, if any, is thrown away.
    func testCancelWhileCheckingCalibratingArmedAndRecording() async throws {
        for target in [CaptureFlowState.checking, .calibrating, .armed, .recording] {
            let scene = try scene()
            let recorder = SyntheticClipRecorder()
            let motion = FixedMotionSource()
            let speech = SilentSpeechGuide()
            let request = try request()
            let box = Recorded<CaptureCoordinator>()
            let source = HookedFrameSource(scene: scene) { _ in
                guard let coordinator = await box.values.first, await coordinator.state == target else { return }
                await coordinator.cancel()
            }
            let coordinator = coordinator(source: source, request: request, motion: motion, recorder: recorder, speech: speech)
            await box.add(coordinator)
            let outcome = await coordinator.run()
            XCTAssertEqual(outcome, .cancelled, "cancel while \(target)")
            let visited = await states(of: coordinator)
            XCTAssertEqual(visited.last, .cancelled)
            XCTAssertTrue(visited.contains(target), "\(visited)")
            let stops = await motion.stopCount
            XCTAssertEqual(stops, 1, "sensors stopped after cancelling while \(target)")
            let discards = await recorder.discardCount
            XCTAssertEqual(discards, target == .recording ? 1 : 0)
            XCTAssertFalse(FileManager.default.fileExists(atPath: request.outputURL.path), "no clip is left behind")
            let lastWords = await speech.spokenTexts.last
            XCTAssertEqual(lastWords, "Capture cancelled.")
        }
    }

    /// With a live picture in which nothing arrives, `cancel()` still ends the capture.
    func testCancelWorksEvenWhenNoFramesArrive() async throws {
        let coordinator = coordinator(source: SilentFrameSource(), request: try request())
        let running = Task { await coordinator.run() }
        await coordinator.cancel()
        let outcome = await running.value
        XCTAssertEqual(outcome, .cancelled)
    }

    func testCancellingTheCallingTaskCancelsTheCapture() async throws {
        let coordinator = coordinator(source: SilentFrameSource(), request: try request())
        let running = Task { await coordinator.run() }
        running.cancel()
        let outcome = await running.value
        XCTAssertEqual(outcome, .cancelled)
        let state = await coordinator.state
        XCTAssertEqual(state, .cancelled)
    }

    // MARK: Manual control

    func testManualStartSkipsTheCountdownAndManualStopKeepsTheClip() async throws {
        let scene = try scene()
        let request = try request(countdown: 30, duration: 60)
        let box = Recorded<CaptureCoordinator>()
        let recordedFrames = Recorded<Int>()
        let source = HookedFrameSource(scene: scene) { frame in
            guard let coordinator = await box.values.first else { return }
            switch await coordinator.state {
            case .armed:
                await coordinator.requestStart()
            case .recording:
                await recordedFrames.add(frame.index)
                if await recordedFrames.values.count == 90 { await coordinator.requestStop() }
            default:
                break
            }
        }
        let coordinator = coordinator(source: source, request: request)
        await box.add(coordinator)
        // Requests at the wrong moment do nothing.
        await coordinator.requestStop()
        await coordinator.requestStart()
        let outcome = await coordinator.run()
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")
        XCTAssertEqual(clip.stopReason, .manual)
        // The hook sees each frame before the coordinator does: it first finds the capture recording one frame
        // after recording began, so the stop it asks for on its 90th such frame arrives after 90 recorded frames.
        XCTAssertEqual(clip.frameCount, 90)
        XCTAssertEqual(clip.metadata.durationSeconds, 1.5, accuracy: 1e-9)
        let visited = await states(of: coordinator)
        XCTAssertEqual(visited, [.checking, .calibrating, .armed, .recording, .reviewing])
    }

    // MARK: Things going wrong

    func testACameraThatCannotDescribeItselfFails() async throws {
        struct NoCamera: Error {}
        let source = HookedFrameSource(scene: try scene(), describeError: NoCamera())
        let motion = FixedMotionSource()
        let coordinator = coordinator(source: source, request: try request(), motion: motion)
        let outcome = await coordinator.run()
        XCTAssertEqual(outcome, .failed(.cameraUnavailable))
        let stops = await motion.stopCount
        XCTAssertEqual(stops, 1)
    }

    func testTheLivePictureEndingBeforeRecordingFailsAndWhileRecordingKeepsTheClip() async throws {
        // 1.5 s of standing and nothing more: the picture ends while calibrating.
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = 60
        config.durationSeconds = 1
        var short = try SyntheticRunner(config: config).generate()
        short.track.frames = []
        short.config.durationSeconds = 0.001
        let early = coordinator(source: LiveScene(run: short, standingSeconds: 1.5).source, request: try request())
        let earlyOutcome = await early.run()
        XCTAssertEqual(earlyOutcome, .failed(.cameraStopped))

        // The picture ends 3.27 s into a recording that was meant to last 60 s: what was filmed is kept.
        let late = coordinator(source: try scene().source, request: try request(countdown: 1, duration: 60))
        let outcome = await late.run()
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")
        XCTAssertEqual(clip.stopReason, .sourceEnded)
        // 8.5 s of scene (510 frames); armed on frame 104, recording from frame 164.
        XCTAssertEqual(clip.frameCount, 510 - 164)
    }

    func testAFrameSourceThatBreaksWhileRecordingFailsAndDiscards() async throws {
        let scene = try scene()
        let recorder = SyntheticClipRecorder()
        let request = try request(countdown: 1, duration: 60)
        // Breaks after 4 s: about 1.3 s into the recording.
        let source = FailingFrameSource(poses: scene.track.frames, nominalFPS: 60, size: scene.track.imageSize, failAfter: 240)
        let coordinator = coordinator(source: source, request: request, recorder: recorder)
        let outcome = await coordinator.run()
        XCTAssertEqual(outcome, .failed(.cameraStopped))
        let discards = await recorder.discardCount
        XCTAssertEqual(discards, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: request.outputURL.path))
        let visited = await states(of: coordinator)
        XCTAssertEqual(visited, [.checking, .calibrating, .armed, .recording, .failed(.cameraStopped)])
    }

    func testARecorderThatCannotStartOrCannotFinishFails() async throws {
        for fault in [BrokenRecorder.Fault.begin, .finish] {
            let recorder = BrokenRecorder(fault)
            let speech = SilentSpeechGuide()
            let coordinator = coordinator(source: try scene().source, request: try request(), recorder: recorder, speech: speech)
            let outcome = await coordinator.run()
            XCTAssertEqual(outcome, .failed(.recorderFailed), "\(fault)")
            let discards = await recorder.discardCount
            XCTAssertEqual(discards, 1, "\(fault)")
            let appended = await recorder.appended
            XCTAssertEqual(appended, fault == .begin ? 0 : 120, "\(fault)")
            let spoken = await speech.spokenTexts
            XCTAssertEqual(spoken.last, "That did not work. Let's try again.")
            XCTAssertFalse(spoken.contains("Done. You can slow down."), "a clip that could not be saved is never announced as done")
        }
    }

    // MARK: Gates

    /// Without a height there is no scale: the capture never leaves the checks, and the voice says why.
    func testMissingHeightKeepsTheCaptureInChecking() async throws {
        let speech = SilentSpeechGuide()
        let coordinator = coordinator(source: try scene().source, request: try request(heightCm: nil), speech: speech)
        let outcome = await coordinator.run()
        XCTAssertEqual(outcome, .failed(.cameraStopped), "the scene ran out while still checking")
        let visited = await states(of: coordinator)
        XCTAssertEqual(visited, [.checking, .failed(.cameraStopped)])
        let snapshot = await coordinator.snapshot
        XCTAssertEqual(snapshot.readiness.blockingCheckIDs.first, .heightEntered)
        let spoken = await speech.spokenTexts
        XCTAssertEqual(spoken.filter { $0 == "Enter your height on the phone." }.count, 1, "said once in 8.5 s, not on every look")
    }

    func testMissingBeltSpeedBlocksATreadmillCapture() async throws {
        let coordinator = coordinator(source: try scene().source, request: try request(beltSpeed: nil))
        let outcome = await coordinator.run()
        XCTAssertEqual(outcome, .failed(.cameraStopped))
        let snapshot = await coordinator.snapshot
        XCTAssertEqual(snapshot.readiness.blockingCheckIDs, [.treadmillSpeedEntered], "everything else is fine; this one gate holds it")
    }

    /// A phone knocked while armed: back to the checks, calibrate again, then carry on to a clip.
    func testAPhoneDisturbedWhileArmedIsRecalibrated() async throws {
        let scene = try scene(standingSeconds: 6)
        // One reading per look (15 a second). Armed on look 26; the phone is knocked on looks 30…35 (0.4 s).
        var script = [MotionSample](repeating: .level(), count: 30)
        script += [MotionSample](repeating: .held(rollDegrees: 25, steadiness: 0.2), count: 6)
        script.append(.level())
        let speech = SilentSpeechGuide()
        let coordinator = coordinator(source: scene.source, request: try request(countdown: 2, duration: 2), motion: FixedMotionSource(script: script),
                                      speech: speech)
        let outcome = await coordinator.run()
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")
        let visited = await states(of: coordinator)
        XCTAssertEqual(visited, [.checking, .calibrating, .armed, .checking, .calibrating, .armed, .recording, .reviewing])
        XCTAssertNotNil(clip.metadata.calibration)
        XCTAssertEqual(clip.metadata.quality.steadiness, 1, "steadiness is what was measured while recording")
        let spoken = await speech.spokenTexts
        XCTAssertTrue(spoken.contains("Let's check the picture again."))
        XCTAssertEqual(spoken.filter { $0 == "Good. Stand still and face the way you will run." }.count, 1, "not explained twice")
    }

    /// A bump shorter than the grace period does not disarm.
    func testABriefBumpWhileArmedIsForgiven() async throws {
        var script = [MotionSample](repeating: .level(), count: 30)
        script += [MotionSample](repeating: .held(rollDegrees: 25, steadiness: 0.2), count: 2)
        script.append(.level())
        let coordinator = coordinator(source: try scene(standingSeconds: 6).source, request: try request(countdown: 2, duration: 2),
                                      motion: FixedMotionSource(script: script))
        let outcome = await coordinator.run()
        XCTAssertNotNil(outcome.clip)
        let visited = await states(of: coordinator)
        XCTAssertEqual(visited, [.checking, .calibrating, .armed, .recording, .reviewing])
    }

    /// A second person in view is a warning, not a stop; the closer (taller) person is taken as the runner.
    func testABystanderDoesNotStopTheCaptureAndTheCloserPersonIsTheRunner() async throws {
        let scene = try scene()
        let bystander = SyntheticBystander.standing(feet: Vector2(x: 300, y: 700), heightPixels: 250, listedFirst: true)
        let coordinator = coordinator(source: scene.source, request: try request(), poseProvider: SyntheticPoseProvider(bystander: bystander))
        var warned = false
        let outcome = await coordinator.run()
        for await snapshot in coordinator.snapshots where snapshot.state == .checking {
            if snapshot.checks[.singlePerson]?.state == .warn { warned = true }
        }
        XCTAssertTrue(warned)
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")
        XCTAssertEqual(try XCTUnwrap(clip.metadata.calibration).ankleToNosePixels, scene.run.standingCalibration.ankleToNosePixels, accuracy: 1e-9,
                       "calibrated on the runner, not on the bystander")
    }

    /// Poor conditions that only warn (60 fps, dim light) do not stop the capture, and show in the metadata.
    func testWarningsLetTheCaptureProceedAndLowerTheQuality() async throws {
        let dim = CameraConditions(selectedFrameRate: 60, exposureDurationSeconds: 1.0 / 60, iso: 2000, freeDiskBytes: 1_000_000_000,
                                   thermalState: .serious, fieldOfViewDegrees: nil)
        let coordinator = coordinator(source: try scene().source, request: try request(), conditions: dim)
        let outcome = await coordinator.run()
        let clip = try XCTUnwrap(outcome.clip, "\(outcome)")
        XCTAssertEqual(clip.metadata.quality.frameRate, 0.6)
        XCTAssertEqual(clip.metadata.fingerprint.fpsTier, .fps60)
        XCTAssertNil(clip.metadata.fingerprint.distanceBucketMeters, "no field of view, no distance")
    }

    /// With no motion sensor the phone cannot be shown to be level, so the gate stays shut.
    func testNoMotionSensorBlocksUnlessTheGateIsRelaxed() async throws {
        let blocked = coordinator(source: try scene().source, request: try request(), motion: FixedMotionSource(script: []))
        let outcome = await blocked.run()
        XCTAssertEqual(outcome, .failed(.cameraStopped))
        let snapshot = await blocked.snapshot
        XCTAssertTrue(snapshot.readiness.blockingCheckIDs.contains(.phoneLevel))

        // An app that decides to film anyway relaxes the two motion gates; gravity is then recorded as unknown.
        let relaxed = CaptureCoordinator(
            request: try request(),
            dependencies: CaptureCoordinator.Dependencies(
                frameSource: try scene().source, poseProvider: SyntheticPoseProvider(), motion: FixedMotionSource(script: []),
                recorder: SyntheticClipRecorder(), speech: SilentSpeechGuide(), conditions: FixedCameraConditions(), clock: clock),
            evaluator: LiveCheckEvaluator(severityOverrides: [.phoneLevel: .advisory, .phoneSteady: .advisory]))
        let relaxedOutcome = await relaxed.run()
        let clip = try XCTUnwrap(relaxedOutcome.clip, "\(relaxedOutcome)")
        XCTAssertFalse(clip.metadata.hasMeasuredGravity)
        XCTAssertEqual(clip.metadata.gravityDown, .imageDown)
        XCTAssertEqual(clip.metadata.quality.steadiness, CaptureQualityScorer.unknownTermValue)
    }

    func testDefaultConfiguration() {
        let configuration = CaptureCoordinator.Configuration()
        XCTAssertEqual(configuration.livePoseIntervalSeconds, 1.0 / 15)
        XCTAssertEqual(configuration.readinessHoldSeconds, 0.75)
        XCTAssertEqual(configuration.readinessGraceSeconds, 0.25)
        XCTAssertEqual(configuration.snapshotBufferLimit, 1024)
    }
}
