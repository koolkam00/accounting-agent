import Core
import XCTest
@testable import CaptureKit

/// The full state machine: every transition, illegal events ignored, auto-stop rules, cancel from every state.
final class CaptureFlowTests: XCTestCase {
    private let calibration = StandingCalibration(ankleToNosePixels: 558, legLengthPixels: 291)
    private let ready = CaptureEvent.checksUpdated(isReady: true, isDeviceReady: true)
    private let runnerGone = CaptureEvent.checksUpdated(isReady: false, isDeviceReady: true)
    private let disturbed = CaptureEvent.checksUpdated(isReady: false, isDeviceReady: false)

    private func treadmill(countdown: TimeInterval = 20, duration: TimeInterval = 10) -> CaptureFlow {
        CaptureFlow(configuration: CaptureFlowConfiguration(environment: .treadmill, treadmillTargetDurationSeconds: duration, armedCountdownSeconds: countdown))
    }

    private func outdoor(passes: Int = 2, limit: TimeInterval = 60, countdown: TimeInterval = 5) -> CaptureFlow {
        CaptureFlow(configuration: CaptureFlowConfiguration(environment: .outdoor, outdoorPassTarget: passes, outdoorTimeLimitSeconds: limit,
                                                            armedCountdownSeconds: countdown))
    }

    /// Walks a flow to a state by the shortest legal route.
    private func flow(in state: CaptureFlowState, from start: CaptureFlow? = nil) -> CaptureFlow {
        var flow = start ?? treadmill()
        let route: [CaptureEvent]
        switch state {
        case .setup: route = []
        case .checking: route = [.begin]
        case .calibrating: route = [.begin, ready]
        case .armed: route = [.begin, ready, .calibrationCompleted(calibration)]
        case .recording: route = [.begin, ready, .calibrationCompleted(calibration), .startRequested]
        case .reviewing: route = [.begin, ready, .calibrationCompleted(calibration), .startRequested, .stopRequested]
        case .cancelled: route = [.cancel]
        case .failed(let reason): route = [.begin, .failure(reason)]
        }
        for event in route { flow.handle(event) }
        XCTAssertEqual(flow.state, state)
        return flow
    }

    private var everyEvent: [CaptureEvent] {
        [.begin, ready, runnerGone, disturbed, .calibrationCompleted(calibration), .startRequested, .tick(0.1), .passCompleted, .stopRequested,
         .sourceEnded, .failure(.recorderFailed), .cancel, .retake]
    }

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

    // MARK: Cancel and failure

    /// Task rule: "cancel from every state".
    func testCancelFromEveryState() {
        let expectedEffects: [CaptureFlowState: [CaptureEffect]] = [
            .setup: [], .checking: [.stopSensors], .calibrating: [.stopSensors], .armed: [.stopSensors],
            .recording: [.discardRecording, .stopSensors], .reviewing: [.discardRecording],
        ]
        for state in CaptureFlowState.allStates {
            var flow = flow(in: state)
            let effects = flow.handle(.cancel)
            XCTAssertEqual(flow.state, .cancelled, "cancel from \(state)")
            if case .failed = state {
                XCTAssertEqual(effects, [])
            } else if state == .cancelled {
                XCTAssertEqual(effects, [], "already cancelled: nothing more to do")
            } else {
                XCTAssertEqual(effects, expectedEffects[state], "cancel from \(state)")
            }
            XCTAssertNil(flow.countdownSeconds)
        }
    }

    func testCancelledIsFinal() {
        let cancelled = flow(in: .cancelled)
        for event in everyEvent {
            let transition = cancelled.applying(event)
            XCTAssertFalse(transition.wasHandled, "\(event)")
            XCTAssertEqual(transition.flow, cancelled)
            XCTAssertEqual(transition.effects, [])
        }
    }

    func testFailureFromEveryStateThatIsStillGoing() {
        let expectedEffects: [CaptureFlowState: [CaptureEffect]] = [
            .setup: [], .checking: [.stopSensors], .calibrating: [.stopSensors], .armed: [.stopSensors],
            .recording: [.discardRecording, .stopSensors], .reviewing: [.discardRecording],
        ]
        for (state, effects) in expectedEffects {
            for reason in CaptureFailureReason.allCases {
                var flow = flow(in: state)
                XCTAssertEqual(flow.handle(.failure(reason)), effects, "\(state)")
                XCTAssertEqual(flow.state, .failed(reason))
            }
        }
        // A failure cannot be replaced by another one.
        var failed = flow(in: .failed(.recorderFailed))
        XCTAssertEqual(failed.handle(.failure(.cameraStopped)), [])
        XCTAssertEqual(failed.state, .failed(.recorderFailed))
    }

    func testRetakeStartsAgainFromCheckingWithNothingCarriedOver() {
        for state in [CaptureFlowState.reviewing, .failed(.recorderFailed)] {
            var flow = flow(in: state)
            XCTAssertEqual(flow.handle(.retake), [.startSensors], "\(state)")
            XCTAssertEqual(flow.state, .checking)
            XCTAssertNil(flow.calibration)
            XCTAssertNil(flow.stopReason)
            XCTAssertEqual(flow.recordingElapsed, 0)
            XCTAssertEqual(flow.passesCompleted, 0)
        }
    }

    // MARK: Illegal events

    /// The complete table: every (state, event) pair that is NOT listed here must be ignored — the flow is left
    /// exactly as it was and no effect is produced.
    func testEveryEventOutsideTheTransitionTableIsIgnored() {
        func isLegal(_ state: CaptureFlowState, _ event: CaptureEvent) -> Bool {
            switch (state, event) {
            case (.cancelled, _): return false
            case (_, .cancel): return true
            case (.failed, .retake), (.reviewing, .retake): return true
            case (.failed, _): return false
            case (_, .failure): return true
            case (.setup, .begin): return true
            case (.checking, .checksUpdated(isReady: true, _)): return true
            case (.checking, .sourceEnded), (.calibrating, .sourceEnded), (.armed, .sourceEnded), (.recording, .sourceEnded): return true
            case (.calibrating, .checksUpdated(isReady: false, _)): return true
            case (.calibrating, .calibrationCompleted): return true
            case (.armed, .checksUpdated(_, isDeviceReady: false)): return true
            case (.armed, .tick), (.armed, .startRequested): return true
            case (.recording, .tick), (.recording, .stopRequested): return true
            default: return false
            }
        }
        var legal = 0
        var ignored = 0
        for state in CaptureFlowState.allStates {
            let flow = flow(in: state)
            for event in everyEvent {
                let transition = flow.applying(event)
                if isLegal(state, event) {
                    legal += 1
                    XCTAssertTrue(transition.wasHandled, "\(state) should handle \(event)")
                } else {
                    ignored += 1
                    XCTAssertFalse(transition.wasHandled, "\(state) should ignore \(event)")
                    XCTAssertEqual(transition.flow, flow, "\(state) + \(event) changed the flow")
                    XCTAssertEqual(transition.effects, [], "\(state) + \(event) produced effects")
                }
            }
        }
        XCTAssertEqual(legal + ignored, CaptureFlowState.allStates.count * everyEvent.count)
        // setup 3, checking 4, calibrating 6, armed 6, recording 5, reviewing 3, cancelled 0, each failed state 2.
        XCTAssertEqual(legal, 27 + 2 * CaptureFailureReason.allCases.count)
        XCTAssertGreaterThan(ignored, legal)
    }

    func testNonsenseTicksAreIgnored() {
        for state in [CaptureFlowState.armed, .recording] {
            let flow = flow(in: state)
            for seconds in [-1.0, .nan, .infinity] {
                XCTAssertFalse(flow.applying(.tick(seconds)).wasHandled, "\(state) \(seconds)")
            }
        }
        var armed = flow(in: .armed, from: treadmill(countdown: 0))
        XCTAssertEqual(armed.handle(.tick(0)), [.startRecording], "a zero countdown starts on the first tick")
    }

    // MARK: Never a store

    /// Hard constraint (spec §1): "The paywall never appears before the first result or during capture." Every
    /// effect any transition can produce is one of six camera/recorder commands; none shows a store.
    func testNoTransitionEverProducesAnythingButSensorAndRecorderEffects() {
        var seen = Set<String>()
        for start in [treadmill(), outdoor()] {
            for state in CaptureFlowState.allStates {
                var flow = start
                // Reach the state on this configuration, then try every event.
                flow = self.flow(in: state, from: start)
                for event in everyEvent + [.tick(1000)] {
                    for effect in flow.applying(event).effects {
                        seen.insert(String(describing: effect).lowercased())
                    }
                }
            }
        }
        XCTAssertFalse(seen.isEmpty)
        for name in seen {
            XCTAssertTrue(name.hasPrefix("startsensors") || name.hasPrefix("stopsensors") || name.hasPrefix("resetcalibration")
                || name.hasPrefix("startrecording") || name.hasPrefix("stoprecording") || name.hasPrefix("discardrecording"), name)
            for banned in ["paywall", "purchase", "subscri", "store", "entitlement", "upgrade", "offer"] {
                XCTAssertFalse(name.contains(banned), name)
            }
        }
    }

    func testStateFlags() {
        XCTAssertEqual(CaptureFlowState.allStates.filter(\.usesSensors), [.checking, .calibrating, .armed, .recording])
        XCTAssertEqual(CaptureFlowState.allStates.filter(\.isFinished).count, 2 + CaptureFailureReason.allCases.count)
        XCTAssertEqual(CaptureFlowState.failed(.recorderFailed).name, "failed")
        XCTAssertEqual([CaptureFlowState.setup, .checking, .calibrating, .armed, .recording, .reviewing, .cancelled].map(\.name),
                       ["setup", "checking", "calibrating", "armed", "recording", "reviewing", "cancelled"])
    }
}

final class PassCounterTests: XCTestCase {
    private let width = 1920.0

    func testNamedConstants() {
        XCTAssertEqual(PassCounter.defaultExitGapSeconds, 0.4)
        XCTAssertEqual(PassCounter.defaultMinimumTravelShare, 0.4)
    }

    /// A pass: seen, travels at least 40 % of the width, then gone for 0.4 s.
    func testARunThroughThePictureCountsOnceWhenTheRunnerHasGone() {
        var counter = PassCounter()
        var time = 0.0
        var completions = 0
        for step in 0...30 {
            time = Double(step) * 0.1
            if counter.update(runnerX: Double(step) * 64, frameWidth: width, at: time) { completions += 1 }
        }
        XCTAssertEqual(completions, 0, "still in view")
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: time + 0.3), "gone for 0.3 s: not yet")
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: time + 0.4))
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: time + 0.5), "counted once")
        XCTAssertEqual(counter.completedPasses, 1)
    }

    func testSomeoneLeaningIntoTheEdgeIsNotAPass() {
        var counter = PassCounter()
        for step in 0..<10 { _ = counter.update(runnerX: 100 + Double(step) * 20, frameWidth: width, at: Double(step) * 0.1) }
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: 2))
        XCTAssertEqual(counter.completedPasses, 0)
        // Exactly 40 % of the width is enough.
        _ = counter.update(runnerX: 0, frameWidth: width, at: 3)
        _ = counter.update(runnerX: 0.4 * width, frameWidth: width, at: 3.5)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 4))
    }

    func testAFlickerOfTheDetectorDoesNotSplitAPass() {
        var counter = PassCounter()
        _ = counter.update(runnerX: 100, frameWidth: width, at: 0)
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: 0.2), "a short dropout")
        _ = counter.update(runnerX: 1800, frameWidth: width, at: 0.3)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 0.7))
        XCTAssertEqual(counter.completedPasses, 1)
    }

    func testOutAndBackCountsTwoAndResetForgets() {
        var counter = PassCounter()
        _ = counter.update(runnerX: 0, frameWidth: width, at: 0)
        _ = counter.update(runnerX: 1900, frameWidth: width, at: 3)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 3.5))
        _ = counter.update(runnerX: 1900, frameWidth: width, at: 5)
        _ = counter.update(runnerX: 0, frameWidth: width, at: 8)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 8.5))
        XCTAssertEqual(counter.completedPasses, 2)
        counter.reset()
        XCTAssertEqual(counter.completedPasses, 0)
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: 9))
    }
}
