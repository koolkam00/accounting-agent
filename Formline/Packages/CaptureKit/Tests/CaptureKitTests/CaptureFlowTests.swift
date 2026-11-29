import Core
import XCTest
@testable import CaptureKit

/// The state machine's path through a capture: every forward transition, the auto-stop rules, falling back.
/// (Cancel, failure and the table of ignored events are in `CaptureFlowTableTests`.)
final class CaptureFlowTests: CaptureFlowTestCase {
    // MARK: Defaults

    func testDefaultRules() {
        XCTAssertEqual(CaptureFlowConfiguration.defaultTreadmillDurationSeconds, 10, "treadmill: default 10 s")
        XCTAssertEqual(CaptureFlowConfiguration.defaultOutdoorPassTarget, 2)
        XCTAssertEqual(CaptureFlowConfiguration.defaultOutdoorTimeLimitSeconds, 60)
        XCTAssertEqual(CaptureFlowConfiguration(environment: .treadmill).armedCountdownSeconds, 20)
        XCTAssertEqual(CaptureFlowConfiguration(environment: .outdoor).armedCountdownSeconds, 5)
        XCTAssertEqual(CaptureFlowConfiguration(environment: .outdoor, outdoorPassTarget: 0).outdoorPassTarget, 1)
        XCTAssertEqual(CaptureFlow(configuration: CaptureFlowConfiguration(environment: .treadmill)).state, .setup)
    }

    // MARK: The happy path

    /// setup → checking → calibrating → armed → recording → reviewing, with the effects of each step.
    func testHappyPathOnATreadmill() {
        var flow = treadmill(countdown: 3, duration: 10)
        XCTAssertEqual(flow.handle(.begin), [.startSensors])
        XCTAssertEqual(flow.state, .checking)
        XCTAssertEqual(flow.handle(ready), [.resetCalibration])
        XCTAssertEqual(flow.state, .calibrating)
        XCTAssertEqual(flow.handle(.calibrationCompleted(calibration)), [])
        XCTAssertEqual(flow.state, .armed)
        XCTAssertEqual(flow.calibration, calibration)
        XCTAssertEqual(flow.countdownSeconds, 3)
        XCTAssertEqual(flow.handle(.tick(1)), [])
        XCTAssertEqual(flow.countdownSeconds, 2)
        XCTAssertEqual(flow.handle(.tick(0.5)), [])
        XCTAssertEqual(flow.countdownSeconds, 2, "1.5 s left rounds up")
        XCTAssertEqual(flow.handle(.tick(1.5)), [.startRecording])
        XCTAssertEqual(flow.state, .recording)
        XCTAssertNil(flow.countdownSeconds)
        XCTAssertEqual(flow.recordingElapsed, 0)
        XCTAssertEqual(flow.handle(.tick(9.9)), [])
        XCTAssertEqual(flow.handle(.tick(0.1)), [.stopRecording(.targetDurationReached), .stopSensors])
        XCTAssertEqual(flow.state, .reviewing)
        XCTAssertEqual(flow.stopReason, .targetDurationReached)
        XCTAssertEqual(flow.recordingElapsed, 10, accuracy: 1e-9)
        XCTAssertEqual(flow.calibration, calibration, "the calibration travels with the clip")
    }

    // MARK: Auto-stop

    /// Task rule: "treadmill after a target duration (default 10 s)". 2400 ticks of 1/240 s are 10 s.
    func testTreadmillStopsAfterTheTargetDurationCountedInFrames() {
        var flow = flow(in: .recording)
        var ticks = 0
        while flow.state == .recording, ticks < 5000 {
            flow.handle(.tick(1.0 / 240))
            ticks += 1
        }
        XCTAssertEqual(ticks, 2400)
        XCTAssertEqual(flow.stopReason, .targetDurationReached)
        // Passes mean nothing on a treadmill.
        var other = self.flow(in: .recording)
        XCTAssertFalse(other.applying(.passCompleted).wasHandled)
        XCTAssertEqual(other.handle(.passCompleted), [])
        XCTAssertEqual(other.passesCompleted, 0)
    }

    /// Task rule: "outdoor after the configured number of passes or a time limit".
    func testOutdoorStopsAfterTheConfiguredNumberOfPasses() {
        var flow = flow(in: .recording, from: outdoor(passes: 2))
        XCTAssertEqual(flow.handle(.tick(3)), [])
        XCTAssertEqual(flow.handle(.passCompleted), [])
        XCTAssertEqual(flow.passesCompleted, 1)
        XCTAssertEqual(flow.state, .recording)
        XCTAssertEqual(flow.handle(.passCompleted), [.stopRecording(.passesCompleted), .stopSensors])
        XCTAssertEqual(flow.state, .reviewing)
        XCTAssertEqual(flow.stopReason, .passesCompleted)

        var three = self.flow(in: .recording, from: outdoor(passes: 3))
        three.handle(.passCompleted)
        three.handle(.passCompleted)
        XCTAssertEqual(three.state, .recording)
        three.handle(.passCompleted)
        XCTAssertEqual(three.state, .reviewing)
    }

    func testOutdoorStopsAtTheTimeLimitAndKeepsTheClipWhenAPassWasFilmed() {
        var flow = flow(in: .recording, from: outdoor(passes: 2, limit: 30))
        flow.handle(.passCompleted)
        XCTAssertEqual(flow.handle(.tick(29.9)), [])
        XCTAssertEqual(flow.handle(.tick(0.1)), [.stopRecording(.timeLimitReached), .stopSensors])
        XCTAssertEqual(flow.state, .reviewing)
        // The treadmill duration does not apply outdoors.
        var long = self.flow(in: .recording, from: outdoor(limit: 60))
        long.handle(.tick(11))
        XCTAssertEqual(long.state, .recording)
    }

    func testOutdoorTimeLimitWithNoPassFilmedIsAFailureNotAnEmptyClip() {
        var flow = flow(in: .recording, from: outdoor(limit: 30))
        XCTAssertEqual(flow.handle(.tick(30)), [.discardRecording, .stopSensors])
        XCTAssertEqual(flow.state, .failed(.noPassRecorded))
    }

    func testManualStartAndStop() {
        var flow = flow(in: .armed)
        XCTAssertEqual(flow.handle(.startRequested), [.startRecording])
        XCTAssertEqual(flow.handle(.tick(2)), [])
        XCTAssertEqual(flow.handle(.stopRequested), [.stopRecording(.manual), .stopSensors])
        XCTAssertEqual(flow.stopReason, .manual)
        XCTAssertEqual(flow.recordingElapsed, 2)
    }

    func testTheLivePictureEndingWhileRecordingKeepsWhatWasRecorded() {
        var flow = flow(in: .recording)
        XCTAssertEqual(flow.handle(.sourceEnded), [.stopRecording(.sourceEnded), .stopSensors])
        XCTAssertEqual(flow.state, .reviewing)
        for state in [CaptureFlowState.checking, .calibrating, .armed] {
            var early = self.flow(in: state)
            XCTAssertEqual(early.handle(.sourceEnded), [.stopSensors], "\(state)")
            XCTAssertEqual(early.state, .failed(.cameraStopped))
        }
    }

    // MARK: Falling back

    func testLosingReadinessWhileCalibratingGoesBackToChecking() {
        var flow = flow(in: .calibrating)
        XCTAssertEqual(flow.handle(runnerGone), [.resetCalibration])
        XCTAssertEqual(flow.state, .checking)
        XCTAssertEqual(flow.handle(ready), [.resetCalibration])
        XCTAssertEqual(flow.state, .calibrating)
    }

    /// Outdoors the runner walks out of the picture while armed: that must not disarm. A disturbed phone must.
    func testWhileArmedOnlyADisturbedPhoneDisarms() {
        var flow = flow(in: .armed)
        XCTAssertFalse(flow.applying(runnerGone).wasHandled)
        XCTAssertEqual(flow.handle(runnerGone), [])
        XCTAssertEqual(flow.state, .armed)
        XCTAssertEqual(flow.handle(disturbed), [.resetCalibration])
        XCTAssertEqual(flow.state, .checking)
        XCTAssertNil(flow.calibration, "the calibration no longer describes the picture")
        XCTAssertNil(flow.countdownSeconds)
    }

    func testChecksAreIgnoredWhileRecording() {
        var flow = flow(in: .recording)
        for event in [ready, runnerGone, disturbed] {
            XCTAssertFalse(flow.applying(event).wasHandled)
            XCTAssertEqual(flow.handle(event), [])
        }
        XCTAssertEqual(flow.state, .recording)
    }
}
