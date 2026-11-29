import Core
import XCTest
@testable import TestSupport

/// Trunk, head and arms: configured lean, elbow angle and arm swing, arms opposite to the legs.
final class SyntheticUpperBodyTests: XCTestCase {
    func testTrunkLeansByTheConfiguredAngleWithASmallOscillationAtStepFrequency() throws {
        var config = SyntheticRunnerConfig()
        config.trunkLeanDegrees = 9
        config.trunkLeanOscillationDegrees = 3
        let model = try Runs.model(config)
        var leans: [Double] = []
        for step in 0..<2000 {
            let time = model.timing.strideTime * Double(step) / 2000
            leans.append(GroundTruthDefinitions.trunkLeanDegrees(hipMid: model.pelvis.position(at: time), shoulderMid: model.shoulderMid(at: time)))
        }
        XCTAssertEqual(try XCTUnwrap(Stats.mean(leans)), 9, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(leans.max()) - (try XCTUnwrap(leans.min())), 3, accuracy: 1e-3)
        // Most forward at mid-stance.
        let midStance = model.timing.midStanceReference
        XCTAssertEqual(GroundTruthDefinitions.trunkLeanDegrees(hipMid: model.pelvis.position(at: midStance), shoulderMid: model.shoulderMid(at: midStance)), 10.5, accuracy: 1e-9)
        // A rigid trunk when the oscillation is switched off: S6 is then exactly the configured lean.
        config.trunkLeanOscillationDegrees = 0
        XCTAssertEqual(try XCTUnwrap(try Runs.generate(Runs.short(config)).truth.values[.trunkLean]), 9, accuracy: 1e-9)
    }

    func testHeadSitsOnTopOfTheTrunkWithTheNoseInFront() throws {
        let model = try Runs.model(.typical)
        for step in 0..<50 {
            let pose = model.pose(at: Double(step) * 0.013)
            XCTAssertGreaterThan(pose.shoulderMid.y, pose.pelvis.y + 0.4)
            XCTAssertGreaterThan(pose.neck.y, pose.shoulderMid.y)
            XCTAssertGreaterThan(pose.nose.y, pose.neck.y)
            XCTAssertGreaterThan(pose.nose.x, pose.ear.x, "the nose is ahead of the ear in the direction of travel")
            XCTAssertGreaterThan(pose.eye.x, pose.ear.x)
            XCTAssertEqual((pose.shoulderMid - pose.pelvis).length, 0.288 * 1.75, accuracy: 1e-12, "rigid trunk")
        }
    }

    func testElbowAngleAndArmSwingFollowTheConfiguration() throws {
        var config = SyntheticRunnerConfig()
        config.elbowAngleDegrees = 100
        config.elbowAngleRangeDegrees = 30
        config.armSwingDegrees = 60
        let model = try Runs.model(config)
        for side in BodySide.allCases {
            var elbows: [Double] = []
            var upperArms: [Double] = []
            for step in 0..<2000 {
                let arm = model.pose(at: model.timing.strideTime * Double(step) / 2000).arm(side)
                elbows.append(try XCTUnwrap(Angles.angleAtVertex(arm.shoulder, vertex: arm.elbow, arm.wrist)))
                upperArms.append(atan2(arm.elbow.x - arm.shoulder.x, arm.shoulder.y - arm.elbow.y) * 180 / .pi)
                XCTAssertEqual((arm.elbow - arm.shoulder).length, 0.186 * 1.75, accuracy: 1e-12)
                XCTAssertEqual((arm.wrist - arm.elbow).length, 0.146 * 1.75, accuracy: 1e-12)
            }
            XCTAssertEqual(try XCTUnwrap(Stats.mean(elbows)), 100, accuracy: 1e-6, "mean ∠(shoulder, elbow, wrist)")
            XCTAssertEqual(try XCTUnwrap(elbows.max()) - (try XCTUnwrap(elbows.min())), 30, accuracy: 1e-3, "elbow range")
            XCTAssertEqual(try XCTUnwrap(upperArms.max()) - (try XCTUnwrap(upperArms.min())), 60, accuracy: 1e-3, "arm swing")
        }
    }

    /// "Arms swinging opposite to the legs": when a foot lands ahead of the body, the arm of the OTHER side is forward.
    func testArmsSwingOppositeToTheLegs() throws {
        let model = try Runs.model(.typical)
        for side in BodySide.allCases {
            let contact = model.timing.initialContact(side, index: 2)
            let pose = model.pose(at: contact)
            XCTAssertGreaterThan(pose.leg(side).ankle.x, pose.pelvis.x, "the landing foot is ahead of the hips")
            let same = pose.arm(side), other = pose.arm(side.opposite)
            XCTAssertGreaterThan(other.wrist.x, same.wrist.x, "the opposite arm leads")
            XCTAssertGreaterThan(other.elbow.x, other.shoulder.x, "…with its elbow ahead of the shoulder")
            XCTAssertLessThan(same.elbow.x, same.shoulder.x, "the same-side arm is back")
        }
    }

    func testFootKeypointsLieOnTheRigidFoot() throws {
        let model = try Runs.model(.typical)
        for step in 0..<400 {
            let foot = model.leg(.right, at: model.timing.strideTime * Double(step) / 400).foot
            XCTAssertEqual((foot.bigToe - foot.heel).length, 0.152 * 1.75, accuracy: 1e-12)
            XCTAssertEqual((foot.smallToe - foot.heel).length, 0.88 * 0.152 * 1.75, accuracy: 1e-12)
            XCTAssertEqual((foot.bigToe - foot.heel).cross(foot.smallToe - foot.heel), 0, accuracy: 1e-12, "both toes are on the sole line")
            XCTAssertEqual(foot.heel, foot.heelContact, "no heel-keypoint lift configured")
            // The ankle is above the sole line by its height, a quarter of the way along the foot.
            let sole = (foot.bigToe - foot.heel).normalized
            XCTAssertEqual((foot.ankle - foot.heel).dot(sole), 0.26 * 0.152 * 1.75, accuracy: 1e-12)
            XCTAssertEqual(sole.cross(foot.ankle - foot.heel), 0.039 * 1.75, accuracy: 1e-12)
        }
    }
}
