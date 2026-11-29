import Core
import XCTest
@testable import CaptureKit

/// Shared fixtures for the state-machine suites: ready-made flows and the full list of events.
class CaptureFlowTestCase: XCTestCase {
    let calibration = StandingCalibration(ankleToNosePixels: 558, legLengthPixels: 291)
    let ready = CaptureEvent.checksUpdated(isReady: true, isDeviceReady: true)
    let runnerGone = CaptureEvent.checksUpdated(isReady: false, isDeviceReady: true)
    let disturbed = CaptureEvent.checksUpdated(isReady: false, isDeviceReady: false)

    func treadmill(countdown: TimeInterval = 20, duration: TimeInterval = 10) -> CaptureFlow {
        CaptureFlow(configuration: CaptureFlowConfiguration(environment: .treadmill, treadmillTargetDurationSeconds: duration, armedCountdownSeconds: countdown))
    }

    func outdoor(passes: Int = 2, limit: TimeInterval = 60, countdown: TimeInterval = 5) -> CaptureFlow {
        CaptureFlow(configuration: CaptureFlowConfiguration(environment: .outdoor, outdoorPassTarget: passes, outdoorTimeLimitSeconds: limit,
                                                            armedCountdownSeconds: countdown))
    }

    /// Walks a flow to a state by the shortest legal route.
    func flow(in state: CaptureFlowState, from start: CaptureFlow? = nil) -> CaptureFlow {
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

    var everyEvent: [CaptureEvent] {
        [.begin, ready, runnerGone, disturbed, .calibrationCompleted(calibration), .startRequested, .tick(0.1), .passCompleted, .stopRequested,
         .sourceEnded, .failure(.recorderFailed), .cancel, .retake]
    }
}
