import Core
import XCTest
@testable import TestSupport

/// Smoothness of the motion: no jumps anywhere, C1 across the stance/swing transitions, sane joint ranges.
final class SyntheticContinuityTests: XCTestCase {
    private func legPoints(_ leg: LegPose) -> [Vector2] {
        [leg.knee, leg.ankle, leg.foot.heel, leg.foot.bigToe, leg.foot.smallToe]
    }

    /// Guarantee: "trajectories are continuous (bounded frame-to-frame joint speed at 240 fps)".
    /// No joint of a runner at speed v can move faster than a few times v; a discontinuity of even one centimetre
    /// between two frames at 240 fps would be 2.4 m/s on top of that.
    func testFrameToFrameJointSpeedIsBoundedAt240FPS() throws {
        for (name, preset) in Runs.presets {
            var config = Runs.short(preset, seconds: preset.environment == .outdoor ? 9 : 4)
            config.cameraYawDegrees = 0
            let run = try Runs.generate(config)
            let scale = config.resolvedPixelsPerMeter
            // Overground every joint also carries the runner's own speed; on a treadmill it does not.
            let carried = config.environment == .outdoor ? config.speedMetersPerSecond : 0
            let limit = 2.6 * config.speedMetersPerSecond + 2.5 + carried
            var fastest = 0.0
            for (previous, current) in zip(run.cleanTrack.frames, run.cleanTrack.frames.dropFirst()) where current.index == previous.index + 1 {
                for joint in JointName.allCases {
                    guard let a = previous.position(joint), let b = current.position(joint) else { continue }
                    let speed = a.distance(to: b) / scale * config.fps
                    fastest = max(fastest, speed)
                    XCTAssertLessThan(speed, limit, "\(name): \(joint.rawValue) moves at \(speed) m/s between frames \(previous.index) and \(current.index)")
                }
            }
            XCTAssertGreaterThan(fastest, config.speedMetersPerSecond, "\(name): the swing foot must outrun the pelvis")
        }
    }

    /// Guarantee: "no jumps at stance/swing transitions" — position AND velocity are continuous at every initial
    /// contact and toe-off (C1), measured on the continuous model with one-sided differences on each side.
    func testPositionAndVelocityAreContinuousAcrossContactAndToeOff() throws {
        let epsilon = 1e-5
        for (name, preset) in Runs.presets {
            let model = try Runs.model(preset)
            for side in BodySide.allCases {
                let events = [model.timing.initialContact(side, index: 3), model.timing.toeOff(side, index: 3)]
                for time in events {
                    let before2 = legPoints(model.leg(side, at: time - 2 * epsilon))
                    let before1 = legPoints(model.leg(side, at: time - epsilon))
                    let after1 = legPoints(model.leg(side, at: time + epsilon))
                    let after2 = legPoints(model.leg(side, at: time + 2 * epsilon))
                    for index in before1.indices {
                        // C0: across 2ε the point moves no further than a 15 m/s limb could.
                        XCTAssertLessThan(before1[index].distance(to: after1[index]), 15 * 2 * epsilon, "\(name) \(side): position jump at \(time)")
                        // C1: the one-sided velocities agree (allowing for a finite acceleration over 3ε).
                        let velocityBefore = (before1[index] - before2[index]) / epsilon
                        let velocityAfter = (after2[index] - after1[index]) / epsilon
                        XCTAssertLessThan(velocityBefore.distance(to: velocityAfter), 0.05, "\(name) \(side): velocity jump at \(time), point \(index)")
                    }
                }
            }
        }
    }

    /// Fine-grained scan of whole strides: no jump larger than a fast limb covers in one small step, for every joint.
    func testNoDiscontinuityAnywhereInAStride() throws {
        for (name, preset) in Runs.presets {
            let model = try Runs.model(preset)
            let step = model.timing.strideTime / 4000
            let start = model.timing.initialContact(.left, index: 1)
            var previous = model.pose(at: start)
            for index in 1...4000 {
                let pose = model.pose(at: start + Double(index) * step)
                let pairs = zip(legPoints(previous.leftLeg) + legPoints(previous.rightLeg) + [previous.pelvis, previous.shoulderMid, previous.nose, previous.leftArm.wrist, previous.rightArm.wrist],
                                legPoints(pose.leftLeg) + legPoints(pose.rightLeg) + [pose.pelvis, pose.shoulderMid, pose.nose, pose.leftArm.wrist, pose.rightArm.wrist])
                for (a, b) in pairs {
                    XCTAssertLessThan(a.distance(to: b), 16 * step, "\(name): jump at step \(index)")
                }
                previous = pose
            }
        }
    }

    /// Guarantee: "knee flexion within 0…140°", for every frame of every preset, both knees, from the keypoints.
    func testKneeFlexionStaysWithinZeroTo140Degrees() throws {
        for (name, preset) in Runs.presets {
            var config = Runs.short(preset, seconds: preset.environment == .outdoor ? 9 : 3)
            config.cameraYawDegrees = 0
            let run = try Runs.generate(config)
            var deepest = 0.0
            var straightest = 180.0
            for frame in run.cleanTrack.frames {
                for side in BodySide.allCases {
                    guard let hip = frame.position(.hip(side)), let knee = frame.position(.knee(side)), let ankle = frame.position(.ankle(side)),
                          let flexion = Angles.flexion(hip, vertex: knee, ankle) else { continue }
                    XCTAssertGreaterThanOrEqual(flexion, 0, name)
                    XCTAssertLessThanOrEqual(flexion, 140, name)
                    deepest = max(deepest, flexion)
                    straightest = min(straightest, flexion)
                }
            }
            XCTAssertGreaterThan(deepest, 70, "\(name): the swing knee must fold (heel recovery)")
            XCTAssertLessThan(straightest, 30, "\(name): the leg must extend at some point of the stride")
        }
    }

    /// "The knee always bends forward": the knee is never behind the hip→ankle line (model frame: x forward, y up).
    func testKneeAlwaysBendsForward() throws {
        for (name, preset) in Runs.presets {
            let model = try Runs.model(preset)
            let start = model.timing.initialContact(.left, index: 1)
            for step in 0..<1200 {
                let time = start + model.timing.strideTime * Double(step) / 1200
                for side in BodySide.allCases {
                    let leg = model.leg(side, at: time)
                    XCTAssertGreaterThanOrEqual((leg.ankle - leg.hip).cross(leg.knee - leg.hip), -1e-9, "\(name) \(side) at \(time)")
                }
            }
        }
    }

    /// "Just before IC the foot must be descending so that its vertical velocity reaches ~0 exactly at IC."
    /// The landing point is the heel for heel-first and flat landings and the toe for toe-first ones.
    func testLandingPointDescendsAndStopsExactlyAtInitialContact() throws {
        for (name, preset) in Runs.presets {
            let model = try Runs.model(preset)
            for side in BodySide.allCases {
                let contact = model.timing.initialContact(side, index: 2)
                let toeFirst = model.stance(side).strikePitch < 0
                func landingPoint(_ time: Double) -> Vector2 {
                    let foot = model.leg(side, at: time).foot
                    return toeFirst ? foot.bigToe : foot.heelContact
                }
                // Descending for the last 40 ms, and above the ground all the way.
                var previousHeight = landingPoint(contact - 0.040).y
                for millisecond in stride(from: 38.0, through: 0.0, by: -2.0) {
                    let height = landingPoint(contact - millisecond / 1000).y
                    XCTAssertLessThan(height, previousHeight + 1e-9, "\(name) \(side): rising \(millisecond) ms before contact")
                    XCTAssertGreaterThanOrEqual(height, -1e-9, name)
                    previousHeight = height
                }
                XCTAssertGreaterThan(landingPoint(contact - 0.020).y, 0.002, "\(name): still clearly in the air 20 ms before contact")
                XCTAssertEqual(landingPoint(contact).y, 0, accuracy: 1e-9, "\(name): on the ground at contact")
                // Velocity over the ground reaches zero at contact, vertically and horizontally.
                let justBefore = (landingPoint(contact) - landingPoint(contact - 1e-5)) / 1e-5
                XCTAssertEqual(justBefore.length, 0, accuracy: 0.02, "\(name) \(side): landing point still moving at contact")
                let wellBefore = (landingPoint(contact - 0.010) - landingPoint(contact - 0.012)) / 0.002
                XCTAssertLessThan(wellBefore.y, -0.05, "\(name) \(side): descending 10 ms before contact")
                XCTAssertGreaterThan(wellBefore.x, 0, "\(name) \(side): still moving forward over the ground before contact")
            }
        }
    }

    /// "Realistic foot clearance and heel recovery": the swing foot stays above the ground and the ankle rises
    /// well above its stance height.
    func testSwingFootClearsTheGroundAndTheHeelRecovers() throws {
        for (name, preset) in Runs.presets {
            let model = try Runs.model(preset)
            for side in BodySide.allCases {
                let toeOff = model.timing.toeOff(side, index: 1)
                let swing = model.timing.swingTime(side)
                var highestAnkle = 0.0
                var lowestSole = Double.infinity
                for step in 1..<600 {
                    let leg = model.leg(side, at: toeOff + swing * Double(step) / 600)
                    XCTAssertFalse(leg.isOnGround, name)
                    highestAnkle = max(highestAnkle, leg.ankle.y)
                    lowestSole = min(lowestSole, leg.foot.heelContact.y, leg.foot.bigToe.y, leg.foot.smallToe.y)
                }
                XCTAssertGreaterThanOrEqual(lowestSole, -1e-6, "\(name) \(side): the foot passes through the ground")
                XCTAssertGreaterThan(highestAnkle, 0.22, "\(name) \(side): no heel recovery")
            }
        }
    }

    /// Stance foot sequence for a heel striker: pitched up at contact, flat, then heel up and rotating about the toe.
    func testHeelFirstStanceRollsFromHeelToFlatToToe() throws {
        let model = try Runs.model(.typical)
        let stance = model.stance(.left)
        XCTAssertEqual(stance.footPlacement(at: 0).pitch * 180 / .pi, 16, accuracy: 1e-9, "configured strike angle at contact")
        XCTAssertGreaterThan(stance.rockerTime, 0.012)
        XCTAssertLessThan(stance.rockerTime, 0.3 * stance.contactTime)
        XCTAssertEqual(stance.footPlacement(at: (stance.rockerTime + stance.heelOffTime) / 2).pitch, 0, "flat in mid-stance")
        var previousPitch = 0.0
        for step in 1...50 {
            let elapsed = stance.heelOffTime + (stance.contactTime - stance.heelOffTime) * Double(step) / 50
            let pitch = stance.footPlacement(at: elapsed).pitch
            XCTAssertLessThan(pitch, previousPitch + 1e-9, "the heel keeps rising until toe-off")
            previousPitch = pitch
        }
        XCTAssertLessThan(previousPitch * 180 / .pi, -35, "heel well up at toe-off")
        XCTAssertGreaterThan(previousPitch * 180 / .pi, -80)
    }

    func testForefootStanceLandsOnTheToeWithTheHeelUp() throws {
        let model = try Runs.model(.forefoot)
        let foot = model.leg(.right, at: model.timing.initialContact(.right, index: 1)).foot
        XCTAssertEqual(foot.bigToe.y, 0, accuracy: 1e-9)
        XCTAssertGreaterThan(foot.heelContact.y, 0.02)
        var flat = SyntheticRunnerConfig()
        flat.footStrikeAngleDegrees = 0
        let flatModel = try Runs.model(flat)
        let flatFoot = flatModel.leg(.right, at: flatModel.timing.initialContact(.right, index: 1)).foot
        XCTAssertEqual(flatFoot.bigToe.y, 0, accuracy: 1e-9)
        XCTAssertEqual(flatFoot.heelContact.y, 0, accuracy: 1e-9)
    }
}
