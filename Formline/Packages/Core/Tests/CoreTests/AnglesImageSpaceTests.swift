import XCTest
@testable import Core

/// Review tests: the sign conventions of `Angles` with concrete pixel coordinates in Core's image space
/// (origin top-left, +x right, **+y down**), the way GaitKit and MetricsKit will call them, and a second formula
/// for the tilt (arccosine of the projection on the plumb line) as an independent check.
final class AnglesImageSpaceTests: XCTestCase {
    private let level = Vector2.imageDown                      // (0, 1): gravity points at the bottom of the frame

    private func tilt(from a: Vector2, to b: Vector2, gravity: Vector2, direction: TravelDirection) throws -> Double {
        let forward = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: direction))
        return try XCTUnwrap(Angles.angleFromVertical(segment: b - a, gravityDown: gravity, forward: forward))
    }

    /// S3 "knee→ankle vs gravity; + = ankle ahead". A runner moving towards the RIGHT edge of a 1920×1080 frame
    /// lands with the knee at (960, 700) and the ankle at (990, 880): 30 px further right and 180 px lower.
    /// tan⁻¹(30/180) = 9.462°.
    func testShankAtContactForBothDirectionsOfTravel() throws {
        let knee = Vector2(x: 960, y: 700)
        let ankleAheadGoingRight = Vector2(x: 990, y: 880)
        XCTAssertEqual(try tilt(from: knee, to: ankleAheadGoingRight, gravity: level, direction: .leftToRight), 9.462, accuracy: 0.001)
        // The very same pixels filmed on the return pass (runner moving LEFT): the ankle now trails the knee.
        XCTAssertEqual(try tilt(from: knee, to: ankleAheadGoingRight, gravity: level, direction: .rightToLeft), -9.462, accuracy: 0.001)
        // Reaching while moving left puts the ankle at SMALLER x.
        XCTAssertEqual(try tilt(from: knee, to: Vector2(x: 930, y: 880), gravity: level, direction: .rightToLeft), 9.462, accuracy: 0.001)
        // Ankle directly under the knee: 0° whichever way the runner travels.
        XCTAssertEqual(try tilt(from: knee, to: Vector2(x: 960, y: 880), gravity: level, direction: .leftToRight), 0, accuracy: 1e-12)
    }

    /// S6 "hipMid→shoulderMid vs gravity; + = forward". The trunk points UP the frame (y decreases): hipMid
    /// (900, 600), shoulderMid (925, 350) for a runner moving right — tan⁻¹(25/250) = 5.711° of forward lean.
    func testTrunkLeanIsPositiveForwardForBothDirections() throws {
        let hipMid = Vector2(x: 900, y: 600)
        XCTAssertEqual(try tilt(from: hipMid, to: Vector2(x: 925, y: 350), gravity: level, direction: .leftToRight), 5.711, accuracy: 0.001)
        XCTAssertEqual(try tilt(from: hipMid, to: Vector2(x: 875, y: 350), gravity: level, direction: .rightToLeft), 5.711, accuracy: 0.001)
        // Shoulders behind the hips: backward lean is negative (the S6 "backward → watch" case).
        XCTAssertEqual(try tilt(from: hipMid, to: Vector2(x: 875, y: 350), gravity: level, direction: .leftToRight), -5.711, accuracy: 0.001)
    }

    /// S10 "hip→knee behind vertical" at toe-off: hip (900, 600), knee (850, 775) for a runner moving right —
    /// the knee is 50 px behind, tan⁻¹(50/175) = 15.945°, so `angleFromVertical` is −15.945 and hip extension +15.945.
    func testThighAtToeOffGivesHipExtensionAfterNegation() throws {
        let raw = try tilt(from: Vector2(x: 900, y: 600), to: Vector2(x: 850, y: 775), gravity: level, direction: .leftToRight)
        XCTAssertEqual(raw, -15.945, accuracy: 0.001)
        XCTAssertEqual(-raw, 15.945, accuracy: 0.001)
    }

    /// "The vertical reference comes from the CoreMotion gravity vector …, not the image axes" (§4.1).
    /// Phone rolled so that gravity is `(sin 10°, cos 10°)` in the image (the ground's far end drops to the left).
    func testTiltedPhoneMeasuresAgainstGravityNotTheImageAxes() throws {
        let radians = Angles.radians(fromDegrees: 10)
        let gravity = Vector2(x: sin(radians), y: cos(radians))
        let knee = Vector2(x: 960, y: 700)
        // A shank hanging exactly along the plumb line reads 0° although it is 10° off the image's y-axis.
        let plumbAnkle = knee + gravity * 180
        XCTAssertEqual(try tilt(from: knee, to: plumbAnkle, gravity: gravity, direction: .leftToRight), 0, accuracy: 1e-9)
        XCTAssertNotEqual(plumbAnkle.x, knee.x)
        // A shank drawn straight down the image is really tilted 10°. With gravity leaning towards +x the ankle
        // sits on the −x side of the plumb line: behind for a runner moving right, ahead for one moving left.
        let imageVerticalAnkle = Vector2(x: 960, y: 880)
        XCTAssertEqual(try tilt(from: knee, to: imageVerticalAnkle, gravity: gravity, direction: .leftToRight), -10, accuracy: 1e-9)
        XCTAssertEqual(try tilt(from: knee, to: imageVerticalAnkle, gravity: gravity, direction: .rightToLeft), 10, accuracy: 1e-9)
        // The travel axis is perpendicular to gravity and keeps pointing towards the side the runner moves to.
        let forward = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: .leftToRight))
        XCTAssertEqual(forward.x, cos(radians), accuracy: 1e-12)
        XCTAssertEqual(forward.y, -sin(radians), accuracy: 1e-12)
        XCTAssertEqual(forward.dot(gravity), 0, accuracy: 1e-12)
        // A hip marker 100 px "forward" along that axis and at the same height has travelled along the ground.
        let hip = Vector2(x: 500, y: 500)
        XCTAssertEqual((hip + forward * 100 - hip).dot(gravity), 0, accuracy: 1e-9)
    }

    /// Independent formula: the unsigned tilt is `acos(|ŝ·ĝ|)`; the sign is the side of the plumb line the far
    /// end lies on. Compared with `angleFromVertical` (which uses `atan2`) over random segments, gravity
    /// directions within ±30° of image-down, and both directions of travel.
    func testAgreesWithTheArccosineFormulaOnRandomGeometry() throws {
        var generator = SeededGenerator(seed: 360)
        var positive = 0
        for _ in 0..<2000 {
            let roll = Angles.radians(fromDegrees: 60 * generator.nextUniform() - 30)
            let gravity = Vector2(x: sin(roll), y: cos(roll)) * (0.5 + generator.nextUniform())
            let segment = Vector2(x: generator.nextGaussian(mean: 0, standardDeviation: 120), y: generator.nextGaussian(mean: 0, standardDeviation: 120))
            guard segment.length > 1 else { continue }
            for direction in TravelDirection.allCases {
                let forward = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: direction))
                let actual = try XCTUnwrap(Angles.angleFromVertical(segment: segment, gravityDown: gravity, forward: forward))
                let cosine = abs(segment.normalized.dot(gravity.normalized))
                let magnitude = Angles.degrees(fromRadians: acos(min(1, cosine)))
                // Which side: the travel axis in image terms is the +x side of gravity's perpendicular, signed by direction.
                let perpendicular = Vector2(x: gravity.y, y: -gravity.x)          // points towards +x for |roll| < 90°
                let side = segment.dot(perpendicular) * direction.sign
                XCTAssertEqual(actual, side >= 0 ? magnitude : -magnitude, accuracy: 1e-6)
                XCTAssertTrue(actual >= -90 && actual <= 90)
                if actual > 0 { positive += 1 }
            }
        }
        XCTAssertEqual(Double(positive), 2000, accuracy: 150, "half of all cases lean forward")
    }

    /// S4 "180° − ∠(hip, knee, ankle)" with pixels: hip (900, 500), knee (930, 690), ankle (905, 880).
    /// Thigh direction (30, 190), shank direction (−25, 190): the angle between them is
    /// tan⁻¹(30/190) + tan⁻¹(25/190) = 8.973° + 7.496° = 16.469° of knee flexion; the included angle is 163.531°.
    func testKneeFlexionFromPixelsAndMirroredRunner() throws {
        let hip = Vector2(x: 900, y: 500), knee = Vector2(x: 930, y: 690), ankle = Vector2(x: 905, y: 880)
        XCTAssertEqual(try XCTUnwrap(Angles.flexion(hip, vertex: knee, ankle)), 16.469, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(hip, vertex: knee, ankle)), 163.531, accuracy: 0.001)
        XCTAssertEqual(AngleConvention.included.displayValue(flexionDegrees: try XCTUnwrap(Angles.flexion(hip, vertex: knee, ankle))), 163.531, accuracy: 0.001)
        // Mirroring the image left–right (the same runner filmed going the other way) changes no joint angle.
        func mirrored(_ p: Vector2) -> Vector2 { Vector2(x: 1920 - p.x, y: p.y) }
        XCTAssertEqual(try XCTUnwrap(Angles.flexion(mirrored(hip), vertex: mirrored(knee), mirrored(ankle))), 16.469, accuracy: 0.001)
        // … but it does flip the handedness reported by signedAngle (x → y is positive with +y down).
        let thigh = knee - hip, shank = ankle - knee
        let turn = try XCTUnwrap(Angles.signedAngle(from: thigh, to: shank))
        XCTAssertEqual(turn, 16.469, accuracy: 0.001, "thigh (30, 190) → shank (−25, 190) turns from +x towards +y")
        let mirroredTurn = try XCTUnwrap(Angles.signedAngle(from: mirrored(knee) - mirrored(hip), to: mirrored(ankle) - mirrored(knee)))
        XCTAssertEqual(mirroredTurn, -16.469, accuracy: 0.001)
        // The law of cosines gives the same included angle from the three side lengths alone.
        let a = hip.distance(to: knee), b = knee.distance(to: ankle), c = hip.distance(to: ankle)
        let included = Angles.degrees(fromRadians: acos((a * a + b * b - c * c) / (2 * a * b)))
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(hip, vertex: knee, ankle)), included, accuracy: 1e-9)
    }
}
