import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// The coordinator off the happy path: cancelling, manual control, failing ports.
final class CaptureCoordinatorBehaviourTests: CaptureCoordinatorTestCase {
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
}
