import Core
import XCTest
import TestSupport

/// What the truth events MEAN, checked with finite differences on the pixels of a 1000 fps noise-free clip.
///
/// Spec §4.6.2: "IC: the first frame where the heel's … vertical velocity crosses ~0 from downward, at its local
/// minimum vertical position, and the foot's horizontal velocity drops toward ground speed. On a treadmill,
/// subtract the belt velocity, so the foot is ~stationary relative to the belt."
/// Spec §4.6.3: "TO: the toe's … vertical velocity exceeds a threshold (configurable, default 0.5 leg-lengths/s)
/// after ≥ 80 ms of stance."
///
/// Rearfoot, midfoot and forefoot landings, on the treadmill and overground.
final class GaitEventKinematicsTests: XCTestCase {
    private struct Clip {
        var name: String
        var run: SyntheticRun
        var measurement: IndependentGaitMeasurement
        var pass: IndependentGaitMeasurement.Pass
        /// Image row of the ground, from the standing calibration frames (the standing heel rests on it).
        var groundDown: Double
    }

    private func clips() throws -> [Clip] {
        var midfoot = SyntheticRunnerConfig.typical
        midfoot.footStrikeAngleDegrees = 4
        var result: [Clip] = []
        for environment in CaptureEnvironment.allCases {
            let landings: [(pattern: FootStrikePattern, base: SyntheticRunnerConfig)] = [
                (.rearfoot, SyntheticRunnerConfig.typical), (.midfoot, midfoot), (.forefoot, SyntheticRunnerConfig.forefoot),
            ]
            for (pattern, base) in landings {
                var config = base
                config.environment = environment
                config.fps = 1000
                config.durationSeconds = 3
                let run = try SyntheticRunner(config: config).generate()
                XCTAssertEqual(run.truth.footStrikePattern, pattern, "the preset lands as named")
                XCTAssertEqual(run.track, run.cleanTrack, "no noise configured: the delivered track is the clean one")
                let measurement = IndependentGaitMeasurement(run: run)
                let pass = try XCTUnwrap(measurement.passes.first)
                let standingHeel = try XCTUnwrap(run.standingFrames.first?.position(.rightHeel))
                result.append(Clip(name: "\(environment.rawValue) \(pattern.rawValue)", run: run, measurement: measurement, pass: pass,
                                   groundDown: standingHeel.dot(measurement.down)))
            }
        }
        return result
    }

    /// Events of the first pass that have at least 60 ms of frames on both sides, with every sole point in view.
    private func interiorEvents(_ clip: Clip, _ kind: GaitEventKind) -> [GaitEvent] {
        clip.run.truth.events.filter { event in
            guard event.kind == kind, event.frameIndex - 60 >= clip.pass.frames.lowerBound, event.frameIndex + 60 < clip.pass.frames.upperBound else { return false }
            return ((event.frameIndex - 60)...(event.frameIndex + 60)).allSatisfy {
                clip.run.track.frames[$0].position(.heel(event.side)) != nil && clip.run.track.frames[$0].position(.bigToe(event.side)) != nil
            }
        }
    }

    /// Position relative to the ground in metres: x forward along travel, y UP from the ground.
    private func ground(_ clip: Clip, _ joint: JointName, _ index: Int) throws -> Vector2 {
        let frame = clip.run.track.frames[index]
        let point = clip.measurement.groundRelative(try XCTUnwrap(frame.position(joint)), at: frame.timestamp, pass: clip.pass)
        let scale = clip.run.truth.metersPerPixel
        return Vector2(x: point.x * clip.pass.direction.sign * scale, y: (clip.groundDown - point.y) * scale)
    }

    /// Central difference over ±1 frame (2 ms), metres per second.
    private func velocity(_ clip: Clip, _ joint: JointName, _ index: Int) throws -> Vector2 {
        let dt = clip.run.track.frames[index + 1].timestamp - clip.run.track.frames[index - 1].timestamp
        return (try ground(clip, joint, index + 1) - ground(clip, joint, index - 1)) / dt
    }

    func testAtInitialContactTheLandingPointStopsDescendingAtItsLowestPointAndStopsMovingOverTheGround() throws {
        for clip in try clips() {
            let contacts = interiorEvents(clip, .initialContact)
            XCTAssertGreaterThanOrEqual(contacts.count, 4, clip.name)
            for event in contacts {
                let k = event.frameIndex
                XCTAssertLessThanOrEqual(abs(clip.run.track.frames[k].timestamp - event.time), 0.0005 + 1e-9, "frameIndex is the nearest frame")
                // The landing point is the sole point that is lower at contact: heel for rear/midfoot, toe for forefoot.
                let heel = try ground(clip, .heel(event.side), k + 2), toe = try ground(clip, .bigToe(event.side), k + 2)
                let landing: JointName = heel.y <= toe.y ? .heel(event.side) : .bigToe(event.side)
                XCTAssertEqual(landing == .bigToe(event.side), clip.run.truth.footStrikePattern == .forefoot, clip.name)

                // Before: above the ground and descending all the way down…
                for d in stride(from: -30, through: -2, by: 1) {
                    let now = try ground(clip, landing, k + d), next = try ground(clip, landing, k + d + 1)
                    XCTAssertGreaterThan(now.y, 0, "\(clip.name): \(-d) ms before contact the landing point is still in the air")
                    XCTAssertGreaterThan(now.y, next.y, "\(clip.name): descending \(-d) ms before contact")
                }
                XCTAssertLessThan(try velocity(clip, landing, k - 10).y, -0.2, "\(clip.name): clearly coming down 10 ms before contact")
                // …and still travelling forward over the ground, more slowly as contact approaches.
                let forwardSpeeds = try [-20, -10, -5, -2].map { try velocity(clip, landing, k + $0).x }
                XCTAssertEqual(forwardSpeeds, forwardSpeeds.sorted(by: >), "\(clip.name): horizontal speed over the ground drops towards 0: \(forwardSpeeds)")
                XCTAssertGreaterThan(forwardSpeeds[1], 0.1, clip.name)

                // After: exactly on the ground (its lowest point of the whole clip), not moving in either direction.
                for d in [2, 5, 10, 20] {
                    let point = try ground(clip, landing, k + d)
                    XCTAssertEqual(point.y, 0, accuracy: 1e-9, "\(clip.name): on the ground \(d) ms after contact")
                    let speed = try velocity(clip, landing, k + d)
                    XCTAssertEqual(speed.x, 0, accuracy: 1e-6, "\(clip.name): no slip \(d) ms after contact")
                    XCTAssertEqual(speed.y, 0, accuracy: 1e-6, "\(clip.name): vertical velocity is 0 \(d) ms after contact")
                }
                // The event is where the motion STOPS: one frame before the nearest frame it had not stopped yet.
                XCTAssertGreaterThan(try ground(clip, landing, k - 1).y, 1e-9, "\(clip.name): contact is not placed late")
                XCTAssertEqual(try ground(clip, landing, k + 1).y, 0, accuracy: 1e-9, "\(clip.name): contact is not placed early")
            }
        }
    }

    func testAtToeOffTheToeLeavesItsRestingPlaceAndRises() throws {
        for clip in try clips() {
            let legLength = try XCTUnwrap(clip.run.profile.legLengthMeters)
            let threshold = 0.5 * legLength                                        // spec default: 0.5 leg-lengths/s
            let toeOffs = interiorEvents(clip, .toeOff)
            XCTAssertGreaterThanOrEqual(toeOffs.count, 4, clip.name)
            for event in toeOffs {
                let k = event.frameIndex
                let toe = JointName.bigToe(event.side)
                // Before: planted on the ground.
                for d in [-40, -20, -10, -2] {
                    XCTAssertEqual(try ground(clip, toe, k + d).y, 0, accuracy: 1e-9, "\(clip.name): toe on the ground \(-d) ms before toe-off")
                    let speed = try velocity(clip, toe, k + d)
                    XCTAssertEqual(speed.x, 0, accuracy: 1e-6, "\(clip.name): toe planted \(-d) ms before toe-off")
                    XCTAssertEqual(speed.y, 0, accuracy: 1e-6, clip.name)
                }
                XCTAssertEqual(try ground(clip, toe, k - 1).y, 0, accuracy: 1e-9, "\(clip.name): toe-off is not placed late")
                // After: the toe rises, monotonically, and moves forward over the ground.
                for d in stride(from: 1, through: 40, by: 1) {
                    let now = try ground(clip, toe, k + d), next = try ground(clip, toe, k + d + 1)
                    XCTAssertGreaterThan(next.y, now.y, "\(clip.name): toe rising \(d) ms after toe-off")
                }
                XCTAssertGreaterThan(try ground(clip, toe, k + 2).y, 1e-5, "\(clip.name): toe-off is not placed early")
                XCTAssertGreaterThan(try velocity(clip, toe, k + 10).x, 0.5, "\(clip.name): the foot swings forward")
                // "TO: the toe's vertical velocity exceeds 0.5 leg-lengths/s": within 10 ms of the true toe-off…
                let crossing = try XCTUnwrap(try (1...40).first { try velocity(clip, toe, k + $0).y > threshold }, clip.name)
                XCTAssertLessThanOrEqual(crossing, 10, "\(clip.name): the toe passes the default threshold \(crossing) ms after toe-off")
            }
        }
    }

    /// "…after ≥ 80 ms of stance": between 80 ms after contact and toe-off the toe never rises faster than the
    /// default threshold, so the spec's detector cannot fire early on heel/toe keypoints.
    func testToeNeverExceedsTheToeOffThresholdDuringStance() throws {
        for clip in try clips() {
            let threshold = 0.5 * (try XCTUnwrap(clip.run.profile.legLengthMeters))
            var checked = 0
            for contact in interiorEvents(clip, .initialContact) {
                guard let toeOff = clip.run.truth.toeOffs.first(where: { $0.side == contact.side && $0.time > contact.time }),
                      toeOff.frameIndex + 2 < clip.pass.frames.upperBound else { continue }
                XCTAssertGreaterThanOrEqual(toeOff.time - contact.time, 0.080, "\(clip.name): stance is longer than the 80 ms guard")
                for index in (contact.frameIndex + 80)..<toeOff.frameIndex {
                    XCTAssertLessThan(try velocity(clip, .bigToe(contact.side), index).y, threshold, "\(clip.name): toe speed in stance, frame \(index)")
                }
                checked += 1
            }
            XCTAssertGreaterThanOrEqual(checked, 3, clip.name)
        }
    }

    /// The same events seen through the ANKLE, which is all Vision gives (no FootPose): the ankle rises through
    /// the default toe-off threshold long before the toe leaves the ground, and keeps sinking after a heel or toe
    /// landing. This is why the spec caps ankle-only S2/S8 at low confidence; pinned here so that a change to the
    /// model that moves these offsets is noticed by whoever tunes GaitKit's ankle fallback against this generator.
    func testAnkleOnlyViewOfTheEventsIsBiasedAsTheSpecExpects() throws {
        for clip in try clips() {
            let threshold = 0.5 * (try XCTUnwrap(clip.run.profile.legLengthMeters))
            for contact in interiorEvents(clip, .initialContact).prefix(3) {
                guard let toeOff = clip.run.truth.toeOffs.first(where: { $0.side == contact.side && $0.time > contact.time }),
                      toeOff.frameIndex + 2 < clip.pass.frames.upperBound else { continue }
                let ankle = JointName.ankle(contact.side)
                // Toe-off: first frame after 80 ms of stance at which the ankle rises faster than the threshold.
                let ankleCrossing = try XCTUnwrap(try ((contact.frameIndex + 80)...toeOff.frameIndex).first { try velocity(clip, ankle, $0).y > threshold },
                                                  "\(clip.name): the ankle passes the threshold before toe-off")
                let early = toeOff.frameIndex - ankleCrossing
                XCTAssertTrue((60...150).contains(early), "\(clip.name): ankle-only toe-off would be \(early) ms early")
                // Contact: the ankle is still coming down for a while after the sole touches (the foot rolls flat).
                XCTAssertLessThan(try velocity(clip, ankle, contact.frameIndex + 5).y, -0.05, "\(clip.name): ankle still descending 5 ms after contact")
                let settle = try XCTUnwrap(try (1...120).first { try abs(velocity(clip, ankle, contact.frameIndex + $0).y) < 0.01 }, clip.name)
                XCTAssertTrue((8...90).contains(settle), "\(clip.name): the ankle only stops descending \(settle) ms after contact")
            }
        }
    }
}
