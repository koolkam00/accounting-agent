import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// Shared fixtures for the coordinator suites: a scratch folder, a short treadmill scene and a coordinator
/// wired to simulated ports.
class CaptureCoordinatorTestCase: XCTestCase {
    var scratch: TemporaryDirectory?
    let clock = ManualDateProvider(Date(timeIntervalSince1970: 1_790_000_000))

    override func setUpWithError() throws {
        scratch = try TemporaryDirectory()
    }

    override func tearDown() {
        scratch?.remove()
        scratch = nil
    }

    /// A short treadmill scene at 60 fps: the runner stands for `standingSeconds`, then runs for 6 s.
    func scene(standingSeconds: Double = 2.5) throws -> LiveScene {
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = 60
        config.durationSeconds = 6
        return LiveScene(run: try SyntheticRunner(config: config).generate(), standingSeconds: standingSeconds)
    }

    func request(countdown: TimeInterval = 1, duration: TimeInterval = 2, heightCm: Double? = 175, beltSpeed: Double? = 3.3) throws -> CaptureRequest {
        CaptureRequest(flow: CaptureFlowConfiguration(environment: .treadmill, treadmillTargetDurationSeconds: duration, armedCountdownSeconds: countdown),
                       profile: RunnerProfile(heightCm: heightCm), treadmillBeltSpeedMetersPerSecond: beltSpeed,
                       outputURL: try XCTUnwrap(scratch).file("clip.\(PoseClipFile.fileExtension)"))
    }

    func coordinator(source: any FrameSource, request: CaptureRequest, motion: any MotionSource = FixedMotionSource(),
                             recorder: any ClipRecorder = SyntheticClipRecorder(), speech: SilentSpeechGuide = SilentSpeechGuide(),
                             poseProvider: SyntheticPoseProvider = SyntheticPoseProvider(),
                             conditions: CameraConditions = .ideal) -> CaptureCoordinator {
        CaptureCoordinator(request: request, dependencies: CaptureCoordinator.Dependencies(
            frameSource: source, poseProvider: poseProvider, motion: motion, recorder: recorder, speech: speech,
            conditions: FixedCameraConditions(conditions), clock: clock))
    }

    func states(of coordinator: CaptureCoordinator) async -> [CaptureFlowState] {
        var result: [CaptureFlowState] = []
        for await snapshot in coordinator.snapshots where result.last != snapshot.state { result.append(snapshot.state) }
        return result
    }
}
