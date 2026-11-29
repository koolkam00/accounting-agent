import Core
import XCTest
@testable import CaptureKit

/// How CoreMotion's device-frame gravity becomes the image-space vertical (`CaptureMetadata.gravityDown`).
final class GravityMapperTests: XCTestCase {
    private let accuracy = 1e-12

    /// Gravity as CoreMotion reports it for a phone held level in each orientation:
    /// portrait `(0, −1, 0)`; upside down `(0, 1, 0)`; bottom edge on the right `(−1, 0, 0)`; on the left `(1, 0, 0)`.
    private let levelGravity: [CaptureOrientation: DeviceGravity] = [
        .portrait: DeviceGravity(x: 0, y: -1, z: 0),
        .portraitUpsideDown: DeviceGravity(x: 0, y: 1, z: 0),
        .landscapeRight: DeviceGravity(x: -1, y: 0, z: 0),
        .landscapeLeft: DeviceGravity(x: 1, y: 0, z: 0),
    ]

    func testALevelPhoneMapsToImageDownInEveryOrientation() throws {
        XCTAssertEqual(Set(levelGravity.keys), Set(CaptureOrientation.allCases))
        for orientation in CaptureOrientation.allCases {
            let gravity = try XCTUnwrap(levelGravity[orientation])
            let attitude = try XCTUnwrap(GravityMapper.attitude(for: gravity, orientation: orientation), "\(orientation)")
            XCTAssertEqual(attitude.gravityDown.x, 0, accuracy: accuracy, "\(orientation)")
            XCTAssertEqual(attitude.gravityDown.y, 1, accuracy: accuracy, "\(orientation)")
            XCTAssertEqual(attitude.rollDegrees, 0, accuracy: accuracy, "\(orientation)")
            XCTAssertEqual(attitude.tiltDegrees, 0, accuracy: accuracy, "\(orientation)")
        }
    }

    /// Portrait, phone turned clockwise by `a` as you look at the screen. The device axes in the world are then
    /// x = (cos a, −sin a), y = (sin a, cos a), so gravity (0, −1) reads (sin a, −cos a, 0). A plumb line in the
    /// scene appears leaning towards screen-RIGHT: image gravity (sin a, cos a).
    func testPortraitRollLeansTheVerticalTheWayThePlumbLineAppears() throws {
        let a = 10.0 * Double.pi / 180
        let attitude = try XCTUnwrap(GravityMapper.attitude(for: DeviceGravity(x: sin(a), y: -cos(a), z: 0), orientation: .portrait))
        XCTAssertEqual(attitude.gravityDown.x, sin(a), accuracy: accuracy)
        XCTAssertEqual(attitude.gravityDown.y, cos(a), accuracy: accuracy)
        // True down leans towards image-right, so the roll is negative by the documented sign.
        XCTAssertEqual(attitude.rollDegrees, -10, accuracy: 1e-9)
    }

    /// The same physical lean must give the same picture whichever way the phone is propped.
    func testTheSameLeanGivesTheSameImageVerticalInEveryOrientation() throws {
        let a = 7.0 * Double.pi / 180
        // In-plane gravity leaning towards screen-right by `a`, written in each orientation's device axes.
        let readings: [CaptureOrientation: DeviceGravity] = [
            .portrait: DeviceGravity(x: sin(a), y: -cos(a), z: 0),                // right = +x, down = −y
            .portraitUpsideDown: DeviceGravity(x: -sin(a), y: cos(a), z: 0),      // right = −x, down = +y
            .landscapeRight: DeviceGravity(x: -cos(a), y: -sin(a), z: 0),         // right = −y, down = −x
            .landscapeLeft: DeviceGravity(x: cos(a), y: sin(a), z: 0),            // right = +y, down = +x
        ]
        for orientation in CaptureOrientation.allCases {
            let attitude = try XCTUnwrap(GravityMapper.attitude(for: try XCTUnwrap(readings[orientation]), orientation: orientation))
            XCTAssertEqual(attitude.gravityDown.x, sin(a), accuracy: accuracy, "\(orientation)")
            XCTAssertEqual(attitude.gravityDown.y, cos(a), accuracy: accuracy, "\(orientation)")
        }
    }

    /// The synthetic camera rolls by `r` with `gravityDown = (−sin r, cos r)`; `rollDegrees` must read `r` back.
    func testRollSignMatchesTheSyntheticCameraConvention() {
        for roll in [-20.0, -3, 0, 3, 20] {
            let r = roll * Double.pi / 180
            XCTAssertEqual(GravityMapper.rollDegrees(gravityDown: Vector2(x: -sin(r), y: cos(r))), roll, accuracy: 1e-9)
            XCTAssertEqual(MotionSample.held(rollDegrees: roll).rollDegrees ?? .nan, roll, accuracy: 1e-9)
            XCTAssertEqual(GravityMapper.rollDegrees(gravityDown: MotionSample.held(rollDegrees: roll).gravityDown ?? .zero), roll, accuracy: 1e-9)
        }
    }

    /// The back camera looks along −z. Leaning the phone back (screen towards the sky, lens up) gives gz > 0.
    func testTiltIsTheElevationOfTheLensAxis() throws {
        let t = 12.0 * Double.pi / 180
        let lookingUp = DeviceGravity(x: 0, y: -cos(t), z: sin(t))
        XCTAssertEqual(try XCTUnwrap(GravityMapper.attitude(for: lookingUp, orientation: .portrait)).tiltDegrees, 12, accuracy: 1e-9)
        let lookingDown = DeviceGravity(x: -cos(t), y: 0, z: -sin(t))
        let attitude = try XCTUnwrap(GravityMapper.attitude(for: lookingDown, orientation: .landscapeRight))
        XCTAssertEqual(attitude.tiltDegrees, -12, accuracy: 1e-9)
        XCTAssertEqual(attitude.gravityDown.y, 1, accuracy: accuracy, "tilt alone does not roll the picture")
        // Flat on a table, screen up: the lens looks straight down.
        XCTAssertEqual(try XCTUnwrap(GravityMapper.tiltDegrees(for: DeviceGravity(x: 0, y: 0, z: -1))), -90, accuracy: 1e-9)
    }

    func testAPhoneLyingFlatHasNoImageVertical() {
        XCTAssertNil(GravityMapper.attitude(for: DeviceGravity(x: 0, y: 0, z: -1), orientation: .portrait))
        // Just under and just over the minimum in-plane share (0.2 of g).
        XCTAssertEqual(GravityMapper.minimumInPlaneShare, 0.2)
        XCTAssertNil(GravityMapper.attitude(for: DeviceGravity(x: 0, y: -0.19, z: -(1 - 0.19 * 0.19).squareRoot()), orientation: .portrait))
        XCTAssertNotNil(GravityMapper.attitude(for: DeviceGravity(x: 0, y: -0.21, z: -(1 - 0.21 * 0.21).squareRoot()), orientation: .portrait))
    }

    func testZeroOrNonFiniteGravityGivesNothing() {
        XCTAssertNil(GravityMapper.attitude(for: DeviceGravity(x: 0, y: 0, z: 0), orientation: .portrait))
        XCTAssertNil(GravityMapper.attitude(for: DeviceGravity(x: .nan, y: -1, z: 0), orientation: .portrait))
        XCTAssertNil(GravityMapper.tiltDegrees(for: DeviceGravity(x: 0, y: 0, z: 0)))
    }

    func testTheResultIsAUnitVectorWhateverTheReadingsLength() throws {
        let attitude = try XCTUnwrap(GravityMapper.attitude(for: DeviceGravity(x: 0.3, y: -2.4, z: 0.5), orientation: .portrait))
        XCTAssertEqual(attitude.gravityDown.length, 1, accuracy: accuracy)
    }

    func testAMotionSampleBuiltFromRawSensorValuesUsesTheMapping() {
        let sample = MotionSample(timestamp: 2, gravity: DeviceGravity(x: -1, y: 0, z: 0), orientation: .landscapeRight, steadiness: 0.8)
        XCTAssertEqual(sample.gravityDown, Vector2(x: 0, y: 1))
        XCTAssertEqual(sample.steadiness, 0.8)
        let flat = MotionSample(timestamp: 2, gravity: DeviceGravity(x: 0, y: 0, z: -1), orientation: .portrait, steadiness: 1)
        XCTAssertNil(flat.gravityDown)
        XCTAssertNil(flat.rollDegrees)
        XCTAssertEqual(flat.tiltDegrees, -90, accuracy: 1e-9)
    }

    /// The back camera's sensor is mounted in `landscapeRight`; portrait needs a quarter turn.
    func testBackCameraRotationAngles() {
        XCTAssertEqual(CaptureOrientation.landscapeRight.backCameraRotationAngle, 0)
        XCTAssertEqual(CaptureOrientation.portrait.backCameraRotationAngle, 90)
        XCTAssertEqual(CaptureOrientation.landscapeLeft.backCameraRotationAngle, 180)
        XCTAssertEqual(CaptureOrientation.portraitUpsideDown.backCameraRotationAngle, 270)
        XCTAssertEqual(CaptureOrientation.allCases.filter(\.isLandscape), [.landscapeRight, .landscapeLeft])
    }
}

final class SteadinessTrackerTests: XCTestCase {
    func testNamedConstants() {
        XCTAssertEqual(SteadinessTracker.defaultWindowSeconds, 1.0)
        XCTAssertEqual(SteadinessTracker.defaultRotationRateForZeroSteadiness, 0.35)
    }

    func testNothingSeenMeansNothingMoved() {
        XCTAssertEqual(SteadinessTracker().steadiness, 1)
        XCTAssertNil(SteadinessTracker().rootMeanSquareRotationRate)
    }

    func testAStillPhoneScoresOneAndAShakingPhoneScoresZero() {
        var still = SteadinessTracker()
        var shaking = SteadinessTracker()
        for step in 0..<60 {
            still.add(rotationRate: 0, at: Double(step) / 60)
            shaking.add(rotationRate: 0.5, at: Double(step) / 60)
        }
        XCTAssertEqual(still.steadiness, 1)
        XCTAssertEqual(shaking.steadiness, 0)
    }

    /// score = 1 − rms / 0.35, so an RMS of 0.035 rad/s (2° per second) is exactly the "steady" threshold 0.9.
    func testTheScoreIsLinearInTheRootMeanSquareRate() {
        var tracker = SteadinessTracker()
        for step in 0..<30 { tracker.add(rotationRate: 0.035, at: Double(step) / 30) }
        XCTAssertEqual(tracker.rootMeanSquareRotationRate ?? .nan, 0.035, accuracy: 1e-12)
        XCTAssertEqual(tracker.steadiness, 0.9, accuracy: 1e-12)
        XCTAssertEqual(SteadinessTracker.steadiness(forRotationRate: 0.175), 0.5, accuracy: 1e-12)
        XCTAssertEqual(SteadinessTracker.steadiness(forRotationRate: -0.175), 0.5, accuracy: 1e-12)
        XCTAssertEqual(SteadinessTracker.steadiness(forRotationRate: .infinity), 0)
    }

    func testOnlyTheLastWindowCounts() {
        var tracker = SteadinessTracker(windowSeconds: 1)
        for step in 0..<10 { tracker.add(rotationRate: 1, at: Double(step) * 0.1) }      // a bump during the first second
        XCTAssertEqual(tracker.steadiness, 0)
        var last = 0.0
        for step in 10..<25 { last = tracker.add(rotationRate: 0, at: Double(step) * 0.1) }
        XCTAssertEqual(last, 1, "the bump is more than a second old")
    }

    func testBadReadingsAreIgnoredAndTimeRunningBackwardsRestarts() {
        var tracker = SteadinessTracker()
        tracker.add(rotationRate: 0.35, at: 1)
        XCTAssertEqual(tracker.add(rotationRate: .nan, at: 1.1), 0)
        XCTAssertEqual(tracker.add(rotationRate: 0, at: 0.5), 1, "an older timestamp starts a fresh window")
        tracker.reset()
        XCTAssertNil(tracker.rootMeanSquareRotationRate)
    }

    func testNonsenseConfigurationFallsBackToTheDefaults() {
        let tracker = SteadinessTracker(windowSeconds: -1, rotationRateForZeroSteadiness: .nan)
        XCTAssertEqual(tracker.windowSeconds, 1)
        XCTAssertEqual(tracker.rotationRateForZeroSteadiness, 0.35)
    }
}
