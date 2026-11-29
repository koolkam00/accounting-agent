import Core
import XCTest
@testable import TestSupport

/// The kinematic guarantees of the synthetic runner. Each test names the guarantee it protects.
final class SyntheticKinematicsTests: XCTestCase {
    // MARK: Rigid segments

    /// Guarantee: "bone lengths constant in the clean model (< 0.5 % at yaw 0)".
    func testBoneLengthsAreConstantInTheCleanTrackForEveryPreset() throws {
        let bones: [(JointName, JointName)] = BodySide.allCases.flatMap { side -> [(JointName, JointName)] in
            [(.hip(side), .knee(side)), (.knee(side), .ankle(side)), (.heel(side), .bigToe(side)), (.ankle(side), .heel(side)),
             (.ankle(side), .bigToe(side)), (.heel(side), .smallToe(side)), (.shoulder(side), .elbow(side)), (.elbow(side), .wrist(side))]
        }
        for (name, preset) in Runs.presets {
            var config = Runs.short(preset)
            config.cameraYawDegrees = 0
            let run = try Runs.generate(config)
            for (a, b) in bones {
                let lengths = run.cleanTrack.frames.compactMap { $0.length(a, b) }
                let median = try XCTUnwrap(Stats.median(lengths), "\(name) \(a)–\(b)")
                let worst = lengths.map { abs($0 - median) / median }.max() ?? 0
                XCTAssertLessThan(worst, 0.005, "\(name): \(a.rawValue)–\(b.rawValue) varies by \(worst * 100) %")
            }
            // Trunk: hipMid → shoulderMid.
            let trunk = run.cleanTrack.frames.compactMap { frame -> Double? in
                guard let hip = frame.hipMid, let shoulder = frame.shoulderMid else { return nil }
                return hip.position.distance(to: shoulder.position)
            }
            let median = try XCTUnwrap(Stats.median(trunk))
            XCTAssertLessThan(trunk.map { abs($0 - median) / median }.max() ?? 0, 0.005, "\(name): trunk")
        }
    }

    func testSegmentLengthsMatchAnthropometricRatiosOfHeight() throws {
        let config = Runs.short(.typical, seconds: 1)
        let run = try Runs.generate(config)
        let scale = config.resolvedPixelsPerMeter
        let frame = try XCTUnwrap(run.cleanTrack.frames.first)
        let height = config.runnerHeightMeters
        // Leg length for %LL = floor → hip = 0.53 × height = thigh + shank + ankle height.
        let thigh = try XCTUnwrap(frame.length(.rightHip, .rightKnee)) / scale
        let shank = try XCTUnwrap(frame.length(.rightKnee, .rightAnkle)) / scale
        XCTAssertEqual(thigh + shank + 0.039 * height, 0.53 * height, accuracy: 1e-9)
        XCTAssertEqual(thigh / shank, 0.245 / 0.246, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(frame.length(.rightHeel, .rightBigToe)) / scale, 0.152 * height, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(frame.length(.rightShoulder, .rightElbow)) / scale, 0.186 * height, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(frame.length(.rightElbow, .rightWrist)) / scale, 0.146 * height, accuracy: 1e-9)
        XCTAssertEqual(run.profile.legLengthCm ?? 0, 0.53 * height * 100, accuracy: 1e-9)
    }

    func testLegLengthOverrideScalesThighAndShank() throws {
        var config = Runs.short(.typical, seconds: 1)
        config.legLengthMetersOverride = 0.98
        let run = try Runs.generate(config)
        let frame = try XCTUnwrap(run.cleanTrack.frames.first)
        let scale = config.resolvedPixelsPerMeter
        let legs = (try XCTUnwrap(frame.length(.rightHip, .rightKnee)) + (try XCTUnwrap(frame.length(.rightKnee, .rightAnkle)))) / scale
        XCTAssertEqual(legs + 0.039 * config.runnerHeightMeters, 0.98, accuracy: 1e-9)
        XCTAssertEqual(run.profile.legLengthCm ?? 0, 98, accuracy: 1e-9)
    }

    // MARK: Planted foot

    /// Guarantee: "planted foot stationary relative to the ground during stance (< 1 mm, both treadmill and outdoor)".
    /// Checked on the pixels of the clean track: the heel keypoint from contact to heel-off and the toe keypoint
    /// from foot-flat to toe-off. On the treadmill "the ground" is the belt, which moves backward at belt speed.
    func testPlantedFootDoesNotSlipOnTreadmillOrOutdoors() throws {
        let cases: [(String, SyntheticRunnerConfig)] = [
            ("treadmill", Runs.short(.typical)), ("treadmill forefoot", Runs.short(.forefoot)), ("treadmill fast", Runs.short(.fast)),
            ("outdoor", Runs.short(.outdoorOutAndBack, seconds: 9)), ("treadmill facing left", {
                var config = Runs.short(.typical)
                config.treadmillNearSide = .left
                return config
            }()),
        ]
        for (name, config) in cases {
            let run = try Runs.generate(config)
            let model = try Runs.model(config)
            let scale = config.resolvedPixelsPerMeter
            let millimetre = scale / 1000
            var checkedStances = 0
            for (contact, toeOff) in run.truth.stances() {
                let pass = try XCTUnwrap(run.truth.passes.first { $0.contains(frameIndex: contact.frameIndex) })
                let stance = model.stance(contact.side)
                let heelWindow = contact.time...(contact.time + stance.heelOffTime)
                let toeWindow = (contact.time + stance.rockerTime)...toeOff.time
                // Position of a point in the ground's own frame: undo the belt on a treadmill.
                func groundPosition(_ point: Vector2, at time: Double) -> Vector2 {
                    guard config.environment == .treadmill else { return point }
                    return Vector2(x: point.x + pass.direction.sign * config.speedMetersPerSecond * time * scale, y: point.y)
                }
                func spread(_ joint: JointName, in window: ClosedRange<Double>) -> Double {
                    let points = run.cleanTrack.frames.filter { window.contains($0.timestamp) }
                        .compactMap { frame in frame.position(joint).map { groundPosition($0, at: frame.timestamp) } }
                    guard let first = points.first else { return 0 }
                    return points.map { $0.distance(to: first) }.max() ?? 0
                }
                // A heel-first or flat landing plants the heel from the first instant; a toe-first landing plants the toe.
                if stance.strikePitch >= 0 {
                    XCTAssertLessThan(spread(.heel(contact.side), in: heelWindow), millimetre, "\(name): heel slips")
                    XCTAssertLessThan(spread(.bigToe(contact.side), in: toeWindow), millimetre, "\(name): toe slips")
                } else {
                    XCTAssertLessThan(spread(.bigToe(contact.side), in: contact.time...toeOff.time), millimetre, "\(name): toe slips")
                }
                checkedStances += 1
            }
            XCTAssertGreaterThan(checkedStances, 6, name)
        }
    }

    /// The same guarantee on the continuous model, where it is exact: the contact point of a stance never moves.
    func testContactPointIsExactlyFixedInTheModelFrame() throws {
        for (name, preset) in Runs.presets {
            let model = try Runs.model(preset)
            for side in BodySide.allCases {
                let contact = model.timing.initialContact(side, index: 2)
                let stance = model.stance(side)
                var previous: (phase: StanceModel.Phase, point: Vector2)?
                for step in 0...400 {
                    let elapsed = stance.contactTime * Double(step) / 400
                    let leg = model.leg(side, at: contact + elapsed)
                    let point = try XCTUnwrap(leg.contactPoint, "\(name): foot must be on the ground during stance")
                    XCTAssertEqual(point.y, 0, accuracy: 1e-12, "\(name): the contact point is on the ground")
                    let phase = stance.phase(at: elapsed)
                    if let previous, previous.phase == phase {
                        XCTAssertEqual(point.distance(to: previous.point), 0, accuracy: 1e-12, "\(name) \(side) \(phase)")
                    }
                    previous = (phase, point)
                    // Nothing else of the foot is below the ground either.
                    XCTAssertGreaterThanOrEqual(min(leg.foot.heelContact.y, leg.foot.bigToe.y), -1e-9, name)
                }
            }
        }
    }

    // MARK: Flight

    /// Guarantee: "a flight phase exists" (duty factor < 0.5): after every toe-off neither foot is on the ground
    /// until the other foot lands.
    func testFlightPhaseExistsBetweenEveryToeOffAndTheNextContact() throws {
        for (name, preset) in Runs.presets where preset.environment == .treadmill {
            let config = Runs.short(preset)
            let run = try Runs.generate(config)
            let model = try Runs.model(config)
            let events = run.truth.events
            var flights = 0
            for (event, next) in zip(events, events.dropFirst()) where event.kind == .toeOff {
                XCTAssertEqual(next.kind, .initialContact, "\(name): a toe-off is followed by a contact")
                XCTAssertEqual(next.side, event.side.opposite, "\(name): …of the other foot")
                XCTAssertGreaterThan(next.time - event.time, 0.02, "\(name): flight time")
                XCTAssertEqual(next.time - event.time, model.timing.flightTime, accuracy: 1e-9, name)
                let middle = (event.time + next.time) / 2
                for side in BodySide.allCases {
                    let leg = model.leg(side, at: middle)
                    XCTAssertFalse(leg.isOnGround, "\(name): \(side) foot must be in the air mid-flight")
                    XCTAssertGreaterThan(min(leg.foot.heelContact.y, leg.foot.bigToe.y), 0.005, name)
                }
                flights += 1
            }
            XCTAssertGreaterThan(flights, 5, name)
            XCTAssertLessThan(try XCTUnwrap(run.truth.values[.dutyFactor]), 50, "\(name): duty factor < 0.5")
        }
    }

    func testContactTimeLongerThanAStepIsRejectedBecauseThereWouldBeNoFlight() {
        var config = SyntheticRunnerConfig()
        config.contactTimeMs = 360      // step time at 170 spm is 353 ms
        XCTAssertThrowsError(try SyntheticRunner(config: config).generate()) { error in
            guard case SyntheticRunnerError.infeasibleKinematics(let reason) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(reason.contains("flight"), reason)
        }
    }

    // MARK: Pelvis

    /// Guarantee: "pelvis lowest near mid-stance", highest mid-flight, peak-to-trough = vertical oscillation.
    func testPelvisIsLowestAtMidStanceAndHighestAtMidFlight() throws {
        for (name, preset) in Runs.presets where preset.environment == .treadmill {
            let config = Runs.short(preset)
            let run = try Runs.generate(config)
            let frames = run.cleanTrack.frames
            let frameTime = 1 / config.fps
            func hipHeight(_ frame: PoseFrame) -> Double { -(frame.hipMid?.y ?? 0) }       // image y points down
            for (contact, toeOff) in run.truth.stances() {
                let inStance = frames.filter { $0.timestamp >= contact.time && $0.timestamp <= toeOff.time }
                let lowest = try XCTUnwrap(inStance.min { hipHeight($0) < hipHeight($1) })
                XCTAssertEqual(lowest.timestamp, (contact.time + toeOff.time) / 2, accuracy: 1.5 * frameTime, "\(name): lowest at mid-stance")
            }
            let events = run.truth.events
            for (event, next) in zip(events, events.dropFirst()) where event.kind == .toeOff && next.kind == .initialContact {
                let middle = (event.time + next.time) / 2
                let window = frames.filter { abs($0.timestamp - middle) <= 0.08 }
                let highest = try XCTUnwrap(window.max { hipHeight($0) < hipHeight($1) })
                XCTAssertEqual(highest.timestamp, middle, accuracy: 2.5 * frameTime + abs(config.contactTimeAsymmetryMs) / 4000, "\(name): highest mid-flight")
            }
            let heights = frames.map(hipHeight)
            let range = (try XCTUnwrap(heights.max()) - (try XCTUnwrap(heights.min()))) / config.resolvedPixelsPerMeter
            XCTAssertEqual(range * 100, config.verticalOscillationCm, accuracy: 0.02, "\(name): peak-to-trough")
        }
    }

    func testPelvisMovesForwardAtConstantSpeed() throws {
        let model = try Runs.model(.typical)
        for step in 0..<50 {
            let time = Double(step) * 0.037
            XCTAssertEqual(model.pelvis.forward(at: time), 3.3 * time, accuracy: 1e-12)
            XCTAssertEqual(model.pose(at: time).pelvis.x, 3.3 * time, accuracy: 1e-12)
        }
    }
}
