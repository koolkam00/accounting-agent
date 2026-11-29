import XCTest
@testable import Core

final class AnglesTests: XCTestCase {
    private let tolerance = 1e-9

    private func rotated(_ v: Vector2, byDegrees degrees: Double) -> Vector2 {
        let r = Angles.radians(fromDegrees: degrees)
        return Vector2(x: v.x * cos(r) - v.y * sin(r), y: v.x * sin(r) + v.y * cos(r))
    }

    func testDegreesRadiansRoundTrip() {
        XCTAssertEqual(Angles.degrees(fromRadians: .pi), 180, accuracy: tolerance)
        XCTAssertEqual(Angles.radians(fromDegrees: 90), .pi / 2, accuracy: tolerance)
        XCTAssertEqual(Angles.degrees(fromRadians: Angles.radians(fromDegrees: 37.5)), 37.5, accuracy: tolerance)
    }

    func testWrappedDegrees() {
        XCTAssertEqual(Angles.wrappedDegrees(190), -170, accuracy: tolerance)
        XCTAssertEqual(Angles.wrappedDegrees(-190), 170, accuracy: tolerance)
        XCTAssertEqual(Angles.wrappedDegrees(180), 180, accuracy: tolerance)
        XCTAssertEqual(Angles.wrappedDegrees(-180), 180, accuracy: tolerance)
        XCTAssertEqual(Angles.wrappedDegrees(725), 5, accuracy: tolerance)
        XCTAssertEqual(Angles.wrappedDegrees(0), 0, accuracy: tolerance)
        XCTAssertTrue(Angles.wrappedDegrees(.nan).isNaN)
    }

    // MARK: - angleAtVertex

    func testAngleAtVertexKnownAngles() throws {
        let vertex = Vector2(x: 10, y: 20)
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(Vector2(x: 15, y: 20), vertex: vertex, Vector2(x: 10, y: 27))), 90, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(Vector2(x: 10, y: 10), vertex: vertex, Vector2(x: 10, y: 35))), 180, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(Vector2(x: 10, y: 10), vertex: vertex, Vector2(x: 10, y: 5))), 0, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(Vector2(x: 11, y: 20), vertex: vertex, Vector2(x: 13, y: 23))), 45, accuracy: tolerance)
        // Equilateral triangle.
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(Vector2(x: 1, y: 0), vertex: .zero, Vector2(x: 0.5, y: 3.0.squareRoot() / 2))), 60, accuracy: tolerance)
    }

    func testAngleAtVertexIsSymmetricAndInvariantToRigidMotionAndScale() throws {
        let a = Vector2(x: 3, y: -1), vertex = Vector2(x: 1, y: 2), c = Vector2(x: -2, y: 0.5)
        let reference = try XCTUnwrap(Angles.angleAtVertex(a, vertex: vertex, c))
        XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(c, vertex: vertex, a)), reference, accuracy: tolerance)
        XCTAssertTrue((0...180).contains(reference))
        let shift = Vector2(x: 400, y: -250)
        for degrees in [17.0, 90, 201] {
            let moved = [a, vertex, c].map { rotated($0, byDegrees: degrees) * 3.7 + shift }
            XCTAssertEqual(try XCTUnwrap(Angles.angleAtVertex(moved[0], vertex: moved[1], moved[2])), reference, accuracy: 1e-8)
        }
    }

    func testAngleAtVertexDegenerateIsNil() {
        let p = Vector2(x: 1, y: 1)
        XCTAssertNil(Angles.angleAtVertex(p, vertex: p, Vector2(x: 2, y: 2)))
        XCTAssertNil(Angles.angleAtVertex(Vector2(x: 2, y: 2), vertex: p, p))
        XCTAssertNil(Angles.angleAtVertex(Vector2(x: .nan, y: 0), vertex: p, Vector2(x: 2, y: 2)))
        XCTAssertNil(Angles.angleAtVertex(Vector2(x: 0, y: 0), vertex: p, Vector2(x: .infinity, y: 2)))
    }

    /// S4: knee flexion = 180° − ∠(hip, knee, ankle); 0° = straight.
    func testFlexionIsZeroForAStraightLimb() throws {
        let hip = Vector2(x: 100, y: 100), knee = Vector2(x: 100, y: 200)
        XCTAssertEqual(try XCTUnwrap(Angles.flexion(hip, vertex: knee, Vector2(x: 100, y: 300))), 0, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.flexion(hip, vertex: knee, Vector2(x: 0, y: 200))), 90, accuracy: tolerance)
        // Shank swung back 20° from the thigh line.
        let ankle = knee + rotated(Vector2(x: 0, y: 100), byDegrees: 20)
        XCTAssertEqual(try XCTUnwrap(Angles.flexion(hip, vertex: knee, ankle)), 20, accuracy: 1e-8)
        XCTAssertNil(Angles.flexion(hip, vertex: hip, knee))
    }

    // MARK: - signedAngle

    func testSignedAngleSignFollowsCrossProduct() throws {
        let x = Vector2(x: 1, y: 0), y = Vector2(x: 0, y: 1)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: x, to: y)), 90, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: y, to: x)), -90, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: x, to: x * 5)), 0, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: x, to: x * -2)), 180, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: x, to: Vector2(x: 1, y: 1))), 45, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: x, to: Vector2(x: -1, y: -1))), -135, accuracy: tolerance)
    }

    func testSignedAngleIsAntisymmetricAndAdditive() throws {
        let a = Vector2(x: 2, y: 1), b = rotated(a, byDegrees: 35), c = rotated(a, byDegrees: 80)
        let ab = try XCTUnwrap(Angles.signedAngle(from: a, to: b))
        XCTAssertEqual(ab, 35, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: b, to: a)), -ab, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.signedAngle(from: a, to: c)), ab + (try XCTUnwrap(Angles.signedAngle(from: b, to: c))), accuracy: 1e-8)
        XCTAssertNil(Angles.signedAngle(from: .zero, to: a))
        XCTAssertNil(Angles.signedAngle(from: a, to: .zero))
        XCTAssertNil(Angles.signedAngle(from: a, to: Vector2(x: .nan, y: 1)))
    }

    // MARK: - angleFromVertical (sign convention for S3, S6, S10)

    private let down = Vector2.imageDown
    private let leftToRight = Vector2(x: 1, y: 0)
    private let rightToLeft = Vector2(x: -1, y: 0)

    /// S3 "knee→ankle vs gravity; + = ankle ahead": the documented example.
    func testShankAngleIsPositiveWhenTheAnkleIsAheadOfTheKnee() throws {
        let knee = Vector2(x: 100, y: 200), ankle = Vector2(x: 110, y: 300)
        let angle = try XCTUnwrap(Angles.angleFromVertical(segment: ankle - knee, gravityDown: down, forward: leftToRight))
        XCTAssertEqual(angle, 5.710593137499643, accuracy: 1e-9)       // atan(10/100)
        let behind = try XCTUnwrap(Angles.angleFromVertical(segment: Vector2(x: 90, y: 300) - knee, gravityDown: down, forward: leftToRight))
        XCTAssertEqual(behind, -5.710593137499643, accuracy: 1e-9)
    }

    /// S6 "hipMid→shoulderMid vs gravity; + = forward": the segment points UP, the sign still means "far end forward".
    func testTrunkLeanIsPositiveWhenTheShouldersAreAheadOfTheHips() throws {
        let hipMid = Vector2(x: 100, y: 200), shoulderMid = Vector2(x: 108, y: 120)
        let lean = try XCTUnwrap(Angles.angleFromVertical(segment: shoulderMid - hipMid, gravityDown: down, forward: leftToRight))
        XCTAssertEqual(lean, 5.710593137499643, accuracy: 1e-9)        // atan(8/80)
        let backward = try XCTUnwrap(Angles.angleFromVertical(segment: Vector2(x: 92, y: 120) - hipMid, gravityDown: down, forward: leftToRight))
        XCTAssertLessThan(backward, 0, "backward lean is negative (S6: backward → watch)")
    }

    /// S10 "hip→knee behind vertical": negative here, so hip extension is the negated value.
    func testThighBehindVerticalIsNegative() throws {
        let hip = Vector2(x: 100, y: 200), knee = Vector2(x: 80, y: 290)
        let angle = try XCTUnwrap(Angles.angleFromVertical(segment: knee - hip, gravityDown: down, forward: leftToRight))
        XCTAssertEqual(angle, -12.528807709151511, accuracy: 1e-9)     // −atan(20/90)
        XCTAssertEqual(-angle, 12.528807709151511, accuracy: 1e-9, "hip extension")
    }

    func testSameSegmentFlipsSignWhenTheRunnerTravelsTheOtherWay() throws {
        let segment = Vector2(x: 10, y: 100)
        let ltr = try XCTUnwrap(Angles.angleFromVertical(segment: segment, gravityDown: down, forward: leftToRight))
        let rtl = try XCTUnwrap(Angles.angleFromVertical(segment: segment, gravityDown: down, forward: rightToLeft))
        XCTAssertEqual(rtl, -ltr, accuracy: tolerance)
    }

    func testSwappingTheSegmentEndsFlipsTheSign() throws {
        let segment = Vector2(x: 10, y: 100)
        let forwardEnd = try XCTUnwrap(Angles.angleFromVertical(segment: segment, gravityDown: down, forward: leftToRight))
        let swapped = try XCTUnwrap(Angles.angleFromVertical(segment: segment * -1, gravityDown: down, forward: leftToRight))
        XCTAssertEqual(swapped, -forwardEnd, accuracy: tolerance)
    }

    func testVerticalIsZeroAndHorizontalIsNinety() throws {
        XCTAssertEqual(try XCTUnwrap(Angles.angleFromVertical(segment: Vector2(x: 0, y: 50), gravityDown: down, forward: leftToRight)), 0, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.angleFromVertical(segment: Vector2(x: 0, y: -50), gravityDown: down, forward: leftToRight)), 0, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.angleFromVertical(segment: Vector2(x: 50, y: 0), gravityDown: down, forward: leftToRight)), 90, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Angles.angleFromVertical(segment: Vector2(x: -50, y: 0), gravityDown: down, forward: leftToRight)), -90, accuracy: tolerance)
    }

    /// "Vertical always means along gravity": tilting the phone (rotating everything in the image) must not change the angle.
    func testUsesGravityNotTheImageAxes() throws {
        let segment = Vector2(x: 10, y: 100)
        for tilt in [-12.0, 3, 8, 25] {
            let angle = try XCTUnwrap(Angles.angleFromVertical(segment: rotated(segment, byDegrees: tilt),
                                                               gravityDown: rotated(down, byDegrees: tilt),
                                                               forward: rotated(leftToRight, byDegrees: tilt)))
            XCTAssertEqual(angle, 5.710593137499643, accuracy: 1e-8, "tilt \(tilt)")
        }
        // A caller that passes the raw image x-axis as `forward` under a tilted gravity gets the same answer:
        // only the horizontal part of `forward` is used.
        let tilted = try XCTUnwrap(Angles.angleFromVertical(segment: rotated(segment, byDegrees: 8), gravityDown: rotated(down, byDegrees: 8), forward: leftToRight))
        XCTAssertEqual(tilted, 5.710593137499643, accuracy: 1e-8)
        // Gravity need not be unit length.
        XCTAssertEqual(try XCTUnwrap(Angles.angleFromVertical(segment: segment, gravityDown: down * 9.81, forward: leftToRight * 3)), 5.710593137499643, accuracy: 1e-9)
    }

    func testAngleFromVerticalDegenerateIsNil() {
        XCTAssertNil(Angles.angleFromVertical(segment: .zero, gravityDown: down, forward: leftToRight))
        XCTAssertNil(Angles.angleFromVertical(segment: Vector2(x: 1, y: 1), gravityDown: .zero, forward: leftToRight))
        XCTAssertNil(Angles.angleFromVertical(segment: Vector2(x: 1, y: 1), gravityDown: down, forward: .zero))
        XCTAssertNil(Angles.angleFromVertical(segment: Vector2(x: 1, y: 1), gravityDown: down, forward: down), "forward parallel to gravity")
        XCTAssertNil(Angles.angleFromVertical(segment: Vector2(x: .nan, y: 1), gravityDown: down, forward: leftToRight))
    }

    // MARK: - forwardAxis

    func testForwardAxisForALevelPhone() throws {
        XCTAssertEqual(try XCTUnwrap(Angles.forwardAxis(gravityDown: down, direction: .leftToRight)), Vector2(x: 1, y: 0))
        let reverse = try XCTUnwrap(Angles.forwardAxis(gravityDown: down, direction: .rightToLeft))
        XCTAssertEqual(reverse.x, -1, accuracy: tolerance)
        XCTAssertEqual(reverse.y, 0, accuracy: tolerance)
    }

    func testForwardAxisIsPerpendicularToTiltedGravityAndKeepsItsHeading() throws {
        for tilt in [-20.0, -5, 7, 30] {
            let gravity = rotated(down, byDegrees: tilt) * 2
            let forward = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: .leftToRight))
            XCTAssertEqual(forward.length, 1, accuracy: tolerance)
            XCTAssertEqual(forward.dot(gravity), 0, accuracy: 1e-9)
            XCTAssertGreaterThan(forward.x, 0)
            let reverse = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: .rightToLeft))
            XCTAssertEqual(reverse.x, -forward.x, accuracy: tolerance)
            XCTAssertEqual(reverse.y, -forward.y, accuracy: tolerance)
        }
    }

    func testForwardAxisDegenerateIsNil() {
        XCTAssertNil(Angles.forwardAxis(gravityDown: .zero, direction: .leftToRight))
        XCTAssertNil(Angles.forwardAxis(gravityDown: Vector2(x: 1, y: 0), direction: .leftToRight), "gravity along the image x-axis")
        XCTAssertNil(Angles.forwardAxis(gravityDown: Vector2(x: .nan, y: 1), direction: .leftToRight))
    }

    func testForwardAxisFeedsAngleFromVertical() throws {
        let gravity = rotated(down, byDegrees: 6)
        let forward = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: .rightToLeft))
        let shank = rotated(Vector2(x: -10, y: 100), byDegrees: 6)     // ankle 10 px towards −x: ahead for right-to-left travel
        XCTAssertEqual(try XCTUnwrap(Angles.angleFromVertical(segment: shank, gravityDown: gravity, forward: forward)), 5.710593137499643, accuracy: 1e-8)
    }
}
