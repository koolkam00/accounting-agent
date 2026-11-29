import Core
import XCTest
@testable import CaptureKit

/// The state machine off the happy path: cancel from every state, failures, retakes, and the complete table of
/// events that must be ignored.
final class CaptureFlowTableTests: CaptureFlowTestCase {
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
