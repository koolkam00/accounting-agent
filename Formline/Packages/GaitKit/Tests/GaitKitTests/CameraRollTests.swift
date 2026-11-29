import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Spec §4.1: "Gravity. The vertical reference comes from the CoreMotion gravity vector recorded during capture,
/// not the image axes." A rolled camera must not change the events.
final class CameraRollTests: XCTestCase {
    private func run(rollDegrees: Double, footKeypoints: Bool, environment: CaptureEnvironment) throws -> SyntheticRun {
        var config = SyntheticClips.config(.typical, fps: 120, environment: environment, footKeypoints: footKeypoints)
        config.cameraRollDegrees = rollDegrees
        return try SyntheticClips.run(config)
    }

    /// Treadmill: the rolled clip is the level clip rotated about the image centre, gravity vector included, so
    /// every event must come out at the same time (to 0.05 ms) in both keypoint modes.
    func testRolledCameraGivesTheSameEventsOnATreadmill() throws {
        for footKeypoints in [false, true] {
            let level = SyntheticClips.analyze(try run(rollDegrees: 0, footKeypoints: footKeypoints, environment: .treadmill))
            XCTAssertGreaterThan(level.validSteps.count, 10)
            for roll in [-12.0, 4, 12] {
                let rolledRun = try run(rollDegrees: roll, footKeypoints: footKeypoints, environment: .treadmill)
                XCTAssertNotEqual(rolledRun.capture.gravityDown, .imageDown)
                let rolled = SyntheticClips.analyze(rolledRun)
                XCTAssertEqual(rolled.events.count, level.events.count, "roll \(roll)")
                XCTAssertEqual(rolled.passes, level.passes)
                XCTAssertEqual(rolled.steps.map(\.rejection), level.steps.map(\.rejection))
                for (event, reference) in zip(rolled.events, level.events) {
                    XCTAssertEqual(event.kind, reference.kind)
                    XCTAssertEqual(event.side, reference.side)
                    XCTAssertEqual(event.frameIndex, reference.frameIndex)
                    XCTAssertEqual(event.time, reference.time, accuracy: 0.00005, "roll \(roll), foot keypoints \(footKeypoints)")
                }
                XCTAssertEqual(try XCTUnwrap(rolled.scale).metersPerPixel, try XCTUnwrap(level.scale).metersPerPixel, accuracy: 1e-9)
            }
        }
    }

    /// Outdoor: a rolled frame clips slightly different joints at the image edges, so the events in the middle of
    /// each pass are compared; they must agree to 0.5 ms, and so must the speed (0.1 %).
    func testRolledCameraGivesTheSameEventsOutdoors() throws {
        let levelRun = try run(rollDegrees: 0, footKeypoints: false, environment: .outdoor)
        let level = SyntheticClips.analyze(levelRun)
        let rolled = SyntheticClips.analyze(try run(rollDegrees: 8, footKeypoints: false, environment: .outdoor))
        XCTAssertEqual(rolled.passes.map(\.direction), level.passes.map(\.direction))
        XCTAssertEqual(rolled.passes.map(\.nearSide), level.passes.map(\.nearSide))
        var compared = 0
        for reference in level.events {
            let pass = try XCTUnwrap(level.passes.first { $0.contains(frameIndex: reference.frameIndex) })
            let start = levelRun.track.frames[pass.firstFrameIndex].timestamp
            let end = levelRun.track.frames[pass.lastFrameIndex].timestamp
            guard reference.time > start + 0.6, reference.time < end - 0.6 else { continue }
            let match = try XCTUnwrap(rolled.events.filter { $0.kind == reference.kind && $0.side == reference.side }
                .min { abs($0.time - reference.time) < abs($1.time - reference.time) })
            XCTAssertEqual(match.time, reference.time, accuracy: 0.0005)
            compared += 1
        }
        XCTAssertGreaterThan(compared, 12)
        let levelSpeed = try XCTUnwrap(level.speedMetersPerSecond)
        XCTAssertEqual(try XCTUnwrap(rolled.speedMetersPerSecond), levelSpeed, accuracy: 0.001 * levelSpeed)
    }

    /// The control: the same rolled clip analysed with the image axes as "vertical" does move the events, so the
    /// agreement above is the gravity vector's doing.
    func testIgnoringGravityOnARolledClipMovesTheEvents() throws {
        let level = SyntheticClips.analyze(try run(rollDegrees: 0, footKeypoints: false, environment: .treadmill))
        let rolledRun = try run(rollDegrees: 12, footKeypoints: false, environment: .treadmill)
        var capture = rolledRun.capture
        capture.gravityDown = .imageDown
        let wrong = GaitAnalyzer().analyze(GaitInput(track: rolledRun.track, capture: capture, profile: rolledRun.profile))
        var largest = 0.0
        for reference in level.events {
            guard let match = wrong.events.filter({ $0.kind == reference.kind && $0.side == reference.side })
                .min(by: { abs($0.time - reference.time) < abs($1.time - reference.time) }) else {
                largest = .infinity
                continue
            }
            largest = max(largest, abs(match.time - reference.time))
        }
        XCTAssertGreaterThan(largest, 0.002, "with the wrong vertical at least one event moves by more than 2 ms (measured: 14.5 ms)")
    }
}
