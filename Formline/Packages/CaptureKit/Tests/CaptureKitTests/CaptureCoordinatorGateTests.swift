import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// The live gates as the coordinator applies them: what holds a capture back, what only warns, and what
/// happens when the phone is disturbed.
final class CaptureCoordinatorGateTests: CaptureCoordinatorTestCase {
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

    /// Poor conditions that only warn (60 fps frames, dim light, a warm and nearly full phone) do not stop the
    /// capture, and show in the metadata.
    func testWarningsLetTheCaptureProceedAndLowerTheQuality() async throws {
        let dim = CameraConditions(selectedFrameRate: nil, exposureDurationSeconds: 1.0 / 60, iso: 2000, freeDiskBytes: 1_000_000_000,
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
