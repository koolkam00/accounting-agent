import Core
import XCTest
import TestSupport

/// Sweep: speed 2.5–5.0 m/s × cadence 150–200 spm × 60/120/240 fps. `generate()` must either succeed with every
/// kinematic invariant holding or throw `infeasibleKinematics` — "never emit a broken pose".
///
/// Everything is checked on the PIXELS of the generated track through the public API, not on the model.
final class KinematicSweepTests: XCTestCase {
    private static let speeds: [Double] = [2.5, 3.0, 3.5, 4.0, 4.5, 5.0]
    private static let cadences: [Double] = [150, 160, 170, 180, 190, 200]
    private static let frameRates: [Double] = [60, 120, 240]

    private enum Outcome {
        case generated(SyntheticRun)
        case infeasible(String)
    }

    /// Two families: the default runner with only speed and cadence changed (contact time stays 250 ms, so the
    /// faster half cannot be performed), and `typical(speed:)` with the cadence overridden.
    private static func configurations() -> [(label: String, config: SyntheticRunnerConfig)] {
        var result: [(String, SyntheticRunnerConfig)] = []
        for family in ["default", "typical(speed:)"] {
            for speed in speeds {
                for cadence in cadences {
                    var config = family == "default" ? SyntheticRunnerConfig() : SyntheticRunnerConfig.typical(speed: speed)
                    config.speedMetersPerSecond = speed
                    config.cadenceSPM = cadence
                    config.durationSeconds = 2
                    result.append(("\(family) \(speed) m/s \(Int(cadence)) spm", config))
                }
            }
        }
        return result
    }

    private func attempt(_ config: SyntheticRunnerConfig, _ label: String) -> Outcome? {
        do {
            return .generated(try SyntheticRunner(config: config).generate())
        } catch SyntheticRunnerError.infeasibleKinematics(let reason) {
            XCTAssertFalse(reason.isEmpty, "\(label): an infeasible gait must say why")
            return .infeasible(reason)
        } catch {
            XCTFail("\(label): threw \(error) — only infeasibleKinematics is acceptable for a meaningful configuration")
            return nil
        }
    }

    func testEveryCombinationEitherGeneratesAValidGaitOrIsRefusedAtEveryFrameRate() throws {
        var generated = 0
        var refused = 0
        for (label, base) in Self.configurations() {
            var feasibility: Set<Bool> = []
            for fps in Self.frameRates {
                var config = base
                config.fps = fps
                switch attempt(config, label) {
                case .generated(let run):
                    feasibility.insert(true)
                    try assertKinematicInvariants(run, "\(label) @\(Int(fps)) fps")
                    generated += 1
                case .infeasible:
                    feasibility.insert(false)
                    refused += 1
                case nil:
                    break
                }
            }
            XCTAssertEqual(feasibility.count, 1, "\(label): whether a gait can be performed must not depend on the frame rate")
        }
        XCTAssertGreaterThanOrEqual(generated, 3 * 40, "most of the grid is performable (\(generated) generated, \(refused) refused)")
        XCTAssertGreaterThan(refused, 0, "the grid reaches gaits a rigid leg cannot perform, and they are refused")
    }

    /// The same grid sampled at 1000 fps, where the finer claims can be seen in the picture: the planted foot
    /// never slips (contacts found from stationarity are exactly the truth events), every joint moves at a
    /// plausible speed, and the swing looks like running (heel recovery, knee drive, ground clearance).
    func testEveryGeneratedGaitHasNoSlipAndLooksLikeRunningAt1000FPS() throws {
        var checked = 0
        for (label, base) in Self.configurations() {
            var config = base
            config.fps = 1000
            guard case .generated(let run) = attempt(config, label) else { continue }
            try assertKinematicInvariants(run, "\(label) @1000 fps")
            let measurement = IndependentGaitMeasurement(run: run)
            let pass = try XCTUnwrap(measurement.passes.first)

            // No slip: stationarity in the picture finds the truth contacts, start to end, and nothing else.
            let complete = measurement.contacts.filter { $0.initialContact != nil && $0.toeOff != nil }
            XCTAssertGreaterThanOrEqual(complete.count, 3, label)
            for contact in complete {
                let start = try XCTUnwrap(contact.initialContact), end = try XCTUnwrap(contact.toeOff)
                let truthStart = try XCTUnwrap(run.truth.initialContacts.filter { $0.side == contact.side }.min { abs($0.time - start) < abs($1.time - start) })
                let truthEnd = try XCTUnwrap(run.truth.toeOffs.filter { $0.side == contact.side }.min { abs($0.time - end) < abs($1.time - end) })
                XCTAssertEqual(start, truthStart.time, accuracy: 2e-4, "\(label): a sole point is planted from the truth contact")
                XCTAssertEqual(end, truthEnd.time, accuracy: 2e-4, "\(label): …until the truth toe-off")
                XCTAssertEqual((truthEnd.time - truthStart.time) * 1000, config.contactTimeMs, accuracy: 1e-6, label)
            }
            XCTAssertEqual(measurement.contacts.count, Set(measurement.contacts.map(\.firstPlantedFrame)).count, label)

            // Looks like running: one swing of the near leg.
            let side = pass.nearSide
            let own = measurement.contacts.filter { $0.side == side }
            let swingStart = try XCTUnwrap(own.first { $0.toeOff != nil }, label)
            let swingEnd = try XCTUnwrap(own.first { $0.firstPlantedFrame > swingStart.lastPlantedFrame }, label)
            let swing = (swingStart.lastPlantedFrame + 1)..<swingEnd.firstPlantedFrame
            let ground = try XCTUnwrap(run.standingFrames.first?.position(.heel(side))).y
            let legLength = try XCTUnwrap(run.profile.legLengthMeters)
            let scale = run.truth.metersPerPixel
            var highestHeel = 0.0
            var furthestKnee = -Double.infinity
            var lowestMidSwing = Double.infinity
            var deepestKnee = 0.0
            for index in swing {
                let frame = run.cleanTrack.frames[index]
                let heel = try XCTUnwrap(frame.position(.heel(side))), toe = try XCTUnwrap(frame.position(.bigToe(side)))
                let knee = try XCTUnwrap(frame.position(.knee(side))), hip = try XCTUnwrap(frame.position(.hip(side)))
                highestHeel = max(highestHeel, (ground - heel.y) * scale)
                furthestKnee = max(furthestKnee, (knee.x - hip.x) * pass.direction.sign * scale)
                let share = Double(index - swing.lowerBound) / Double(swing.count)
                if share > 0.15, share < 0.85 { lowestMidSwing = min(lowestMidSwing, (ground - heel.y) * scale, (ground - toe.y) * scale) }
                deepestKnee = max(deepestKnee, try XCTUnwrap(measurement.kneeFlexionDegrees(side: side, at: frame.timestamp, pass: pass)))
            }
            XCTAssertGreaterThan(highestHeel, 0.2 * legLength, "\(label): heel recovery — the heel comes up behind the runner")
            XCTAssertGreaterThan(furthestKnee, 0.2 * legLength, "\(label): knee drive — the knee swings ahead of the hip")
            XCTAssertGreaterThan(lowestMidSwing, 0.005, "\(label): the swinging foot clears the ground")
            XCTAssertTrue((70...130).contains(deepestKnee), "\(label): swing knee flexion \(deepestKnee)°")

            // Nothing teleports: the fastest joint in the picture (the swinging foot) stays below 3 × running speed.
            var fastest = 0.0
            for (previous, frame) in zip(run.cleanTrack.frames, run.cleanTrack.frames.dropFirst()) {
                for (joint, keypoint) in frame.joints {
                    guard let before = previous.joints[joint] else { continue }
                    fastest = max(fastest, keypoint.position.distance(to: before.position) * scale / (frame.timestamp - previous.timestamp))
                }
            }
            XCTAssertLessThan(fastest, 3 * config.speedMetersPerSecond, "\(label): fastest joint \(fastest) m/s")
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 40)
    }

    /// The same promise away from the grid: 150 seeded random gaits in which every gait target moves at once
    /// (including left/right asymmetry, body size and the side facing the camera).
    func testRandomGaitsEitherGenerateAValidGaitOrAreRefused() throws {
        var random = SeededGenerator(seed: 0x5EED_2026)
        func uniform(_ range: ClosedRange<Double>) -> Double { range.lowerBound + (range.upperBound - range.lowerBound) * random.nextUniform() }
        var generated = 0
        var refused = 0
        for index in 0..<150 {
            var config = SyntheticRunnerConfig()
            config.durationSeconds = 1.5
            config.fps = 240
            config.speedMetersPerSecond = uniform(2.5...5.0)
            config.cadenceSPM = uniform(150...200)
            config.contactTimeMs = uniform(150...300)
            config.footLandingFractionOfLegLength = uniform(0.05...0.32)
            config.kneeFlexionAtICDegrees = uniform(3...28)
            config.peakStanceKneeFlexionDegrees = uniform(35...55)
            config.footStrikeAngleDegrees = uniform(-12...24)
            config.verticalOscillationCm = uniform(5...12)
            config.trunkLeanDegrees = uniform(-5...15)
            config.runnerHeightMeters = uniform(1.5...2.0)
            config.contactTimeAsymmetryMs = index % 3 == 0 ? uniform(-20...20) : 0
            config.footLandingAsymmetryFraction = index % 3 == 1 ? uniform(-0.03...0.03) : 0
            config.treadmillNearSide = index % 2 == 0 ? .right : .left
            let label = "random gait \(index) (\(config.speedMetersPerSecond) m/s, \(config.cadenceSPM) spm, contact \(config.contactTimeMs) ms)"
            switch attempt(config, label) {
            case .generated(let run):
                try assertKinematicInvariants(run, label)
                generated += 1
            case .infeasible:
                refused += 1
            case nil:
                break
            }
        }
        XCTAssertGreaterThan(generated, 30, "\(generated) generated, \(refused) refused")
        XCTAssertGreaterThan(refused, 30, "\(generated) generated, \(refused) refused")
    }
}

// MARK: - Invariants every generated treadmill clip must satisfy

extension KinematicSweepTests {
    private static let bones: [(JointName, JointName)] = {
        var pairs: [(JointName, JointName)] = [(.root, .neck), (.neck, .nose)]
        for side in BodySide.allCases {
            let limbs: [(JointName, JointName)] = [
                (.hip(side), .knee(side)), (.knee(side), .ankle(side)), (.ankle(side), .heel(side)), (.heel(side), .bigToe(side)),
                (.heel(side), .smallToe(side)), (.ankle(side), .bigToe(side)), (.shoulder(side), .elbow(side)), (.elbow(side), .wrist(side)),
            ]
            pairs += limbs
        }
        return pairs
    }()

    fileprivate func assertKinematicInvariants(_ run: SyntheticRun, _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let config = run.config
        let frames = run.cleanTrack.frames
        XCTAssertEqual(frames.count, config.frameCount, "\(label): a treadmill runner is in every frame", file: file, line: line)
        XCTAssertEqual(run.track, run.cleanTrack, label, file: file, line: line)
        let pass = try XCTUnwrap(run.truth.passes.first, label, file: file, line: line)
        let forward = pass.direction.sign
        let ground = try XCTUnwrap(run.standingFrames.first?.position(.rightHeel), file: file, line: line).y
        let millimetre = 0.001 / run.truth.metersPerPixel
        let reference = try XCTUnwrap(frames.first, file: file, line: line)

        // Truth: the timing targets are met exactly and running has a flight phase.
        let truth = run.truth
        // (An odd number of step intervals with unequal left and right step times shifts the cadence slightly.)
        XCTAssertEqual(try XCTUnwrap(truth.values[.cadence]), config.cadenceSPM, accuracy: config.contactTimeAsymmetryMs == 0 ? 1e-9 : 1.5,
                       label, file: file, line: line)
        // With a contact-time asymmetry the median over both feet is one foot's time or the mean of the two.
        XCTAssertEqual(try XCTUnwrap(truth.values[.groundContactTime]), config.contactTimeMs, accuracy: abs(config.contactTimeAsymmetryMs) / 2 + 1e-6,
                       label, file: file, line: line)
        XCTAssertEqual(try XCTUnwrap(truth.values[.speed]), config.speedMetersPerSecond, accuracy: 1e-12, label, file: file, line: line)
        XCTAssertLessThan(try XCTUnwrap(truth.values[.dutyFactor]), 50, "\(label): duty factor below 50 % means a flight phase", file: file, line: line)
        XCTAssertEqual(truth.values.count, MetricID.mvpSideMetrics.count, label, file: file, line: line)
        XCTAssertTrue(truth.values.values.allSatisfy(\.isFinite), label, file: file, line: line)
        let contacts = truth.initialContacts
        for (a, b) in zip(contacts, contacts.dropFirst()) {
            XCTAssertEqual(b.side, a.side.opposite, "\(label): feet alternate", file: file, line: line)
            XCTAssertEqual(b.time - a.time, 60 / config.cadenceSPM, accuracy: abs(config.contactTimeAsymmetryMs) / 2000 + 1e-9, label, file: file, line: line)
        }
        for event in truth.events {
            XCTAssertTrue(frames.indices.contains(event.frameIndex), label, file: file, line: line)
            XCTAssertLessThanOrEqual(abs(frames[event.frameIndex].timestamp - event.time), 0.5 / config.fps + 1e-9, "\(label): nearest frame", file: file, line: line)
        }

        // Which foot is in stance at a time, from the truth events alone.
        func inStance(_ side: BodySide, _ time: Double) -> Bool {
            let lastContact = truth.events.last { $0.side == side && $0.kind == .initialContact && $0.time <= time }
            let lastToeOff = truth.events.last { $0.side == side && $0.kind == .toeOff && $0.time <= time }
            guard let lastContact else { return false }
            return lastToeOff.map { $0.time < lastContact.time } ?? true
        }
        let firstEvent: [BodySide: Double] = Dictionary(uniqueKeysWithValues: BodySide.allCases.map { side in
            (side, truth.events.first { $0.side == side }?.time ?? .infinity)
        })

        var failures = 0
        for frame in frames {
            guard failures < 5 else { break }
            XCTAssertEqual(frame.joints.count, JointName.allCases.count, "\(label): frame \(frame.index) has every joint", file: file, line: line)
            for keypoint in frame.joints.values where !(keypoint.x.isFinite && keypoint.y.isFinite && (0...1).contains(keypoint.confidence)) {
                XCTFail("\(label): frame \(frame.index) has a non-finite keypoint", file: file, line: line)
                failures += 1
            }
            // Rigid bones.
            for (a, b) in Self.bones {
                guard let length = distance(frame, a, b), let expected = distance(reference, a, b) else { continue }
                if abs(length - expected) > 1e-6 {
                    XCTFail("\(label): \(a.rawValue)–\(b.rawValue) is \(length) px in frame \(frame.index), \(expected) px in frame 0", file: file, line: line)
                    failures += 1
                }
            }
            for side in BodySide.allCases {
                guard let hip = frame.position(.hip(side)), let knee = frame.position(.knee(side)), let ankle = frame.position(.ankle(side)),
                      let heel = frame.position(.heel(side)), let toe = frame.position(.bigToe(side)), let smallToe = frame.position(.smallToe(side)) else { continue }
                // Knee: 0…140° of flexion and never bent backward (the knee is on the forward side of the hip→ankle line).
                let flexion = 180 - (Angles.angleAtVertex(hip, vertex: knee, ankle) ?? .nan)
                if !(flexion >= -1e-6 && flexion <= 140) {
                    XCTFail("\(label): \(side) knee flexion \(flexion)° in frame \(frame.index)", file: file, line: line)
                    failures += 1
                }
                let bend = (ankle - hip).cross(knee - hip) * forward      // +y is down: forward of the line is negative
                if bend > 1e-6 {
                    XCTFail("\(label): \(side) knee bends backward in frame \(frame.index)", file: file, line: line)
                    failures += 1
                }
                // Ground: nothing below it (0.5 mm tolerance, the generator's own limit); in stance the sole rests exactly on it.
                let lowest = max(heel.y, toe.y, smallToe.y)                 // largest image y = lowest point
                if lowest > ground + 0.5 * millimetre {
                    XCTFail("\(label): \(side) foot is \((lowest - ground) / millimetre) mm below the ground in frame \(frame.index)", file: file, line: line)
                    failures += 1
                }
                guard frame.timestamp > (firstEvent[side] ?? .infinity) else { continue }
                // (to a micrometre: as the heel lifts, the solver lets it dip a few tens of nanometres first)
                if inStance(side, frame.timestamp), abs(lowest - ground) > 0.001 * millimetre {
                    XCTFail("\(label): \(side) foot is in stance but \((ground - lowest) / millimetre) mm off the ground in frame \(frame.index)", file: file, line: line)
                    failures += 1
                }
            }
        }
    }

    private func distance(_ frame: PoseFrame, _ a: JointName, _ b: JointName) -> Double? {
        guard let pa = frame.position(a), let pb = frame.position(b) else { return nil }
        return pa.distance(to: pb)
    }
}
