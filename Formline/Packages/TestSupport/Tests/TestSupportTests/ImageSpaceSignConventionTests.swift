import Core
import XCTest
import TestSupport

/// Sign conventions in IMAGE space (pixels, +x right, +y DOWN), for both travel directions and the treadmill.
/// Spec §4.2: S2 "along travel", S3 "+ = ankle ahead", S6 "+ = forward"; contract B3: "Forward (along travel) =
/// the horizontal axis signed by `TravelDirection.sign`".
///
/// Two readings are checked against truth: raw pixel coordinates (what a person looking at the picture sees) and
/// Core's own `Angles` helpers fed with the capture's gravity vector (what MetricsKit will compute).
final class ImageSpaceSignConventionTests: XCTestCase {
    private struct Scene: Sendable {
        var name: String
        var run: SyntheticRun
    }

    /// The four ways a side-view runner can appear: facing either way on the treadmill, and out-and-back
    /// overground starting in either direction (so each overground clip holds a pass in both directions).
    private static func makeScenes(_ base: SyntheticRunnerConfig, rollDegrees: Double = 0) throws -> [Scene] {
        func make(_ name: String, _ edit: (inout SyntheticRunnerConfig) -> Void) throws -> Scene {
            var config = base
            config.fps = 1000
            config.durationSeconds = 3
            config.cameraRollDegrees = rollDegrees
            edit(&config)
            return Scene(name: name, run: try SyntheticRunner(config: config).generate())
        }
        return [
            try make("treadmill facing image-right") { $0.environment = .treadmill; $0.treadmillNearSide = .right },
            try make("treadmill facing image-left") { $0.environment = .treadmill; $0.treadmillNearSide = .left },
            try make("outdoor left-to-right then back") { $0.environment = .outdoor; $0.firstPassDirection = .leftToRight; $0.durationSeconds = 8 },
            try make("outdoor right-to-left then back") { $0.environment = .outdoor; $0.firstPassDirection = .rightToLeft; $0.durationSeconds = 8 },
        ]
    }

    // Generated once for the whole suite; `nil` when generation failed (the test then regenerates to report why).
    private static let typicalScenes: [Scene]? = try? makeScenes(.typical)
    private static let overstriderScenes: [Scene]? = try? makeScenes(.overstrider)

    private func scenes(_ base: SyntheticRunnerConfig, rollDegrees: Double = 0) throws -> [Scene] {
        if rollDegrees == 0, base == .typical, let cached = Self.typicalScenes { return cached }
        if rollDegrees == 0, base == .overstrider, let cached = Self.overstriderScenes { return cached }
        return try Self.makeScenes(base, rollDegrees: rollDegrees)
    }

    /// Near-side initial contacts well inside a pass, with the frame nearest each one (≤ 0.5 ms away at 1000 fps).
    private func nearContacts(_ run: SyntheticRun) -> [(frame: PoseFrame, pass: RunPass, side: BodySide)] {
        run.truth.initialContacts.compactMap { event in
            guard let pass = run.truth.passes.first(where: { $0.contains(frameIndex: event.frameIndex) }), event.side == pass.nearSide,
                  event.frameIndex > pass.firstFrameIndex + 300, event.frameIndex < pass.lastFrameIndex - 400 else { return nil }
            return (run.track.frames[event.frameIndex], pass, event.side)
        }
    }

    /// "S2 positive when the foot lands ahead of the hips", read straight off the pixel x-coordinates.
    func testS2IsPositiveWhenTheHeelIsAheadOfTheHipsInThePicture() throws {
        for scene in try scenes(.typical) {
            let contacts = nearContacts(scene.run)
            XCTAssertGreaterThanOrEqual(contacts.count, 3, scene.name)
            XCTAssertEqual(Set(scene.run.truth.passes.map(\.direction)).count, scene.run.capture.environment == .outdoor ? 2 : 1, scene.name)
            let legCm = try XCTUnwrap(scene.run.profile.legLengthCm)
            for (frame, pass, side) in contacts {
                let heel = try XCTUnwrap(frame.position(.heel(side))), hips = try XCTUnwrap(frame.hipMid?.position)
                let aheadPixels = (heel.x - hips.x) * pass.direction.sign       // level camera: travel is along image x
                XCTAssertGreaterThan(aheadPixels, 0, "\(scene.name), \(pass.direction): the heel lands ahead of the hips")
                let percent = 100 * (aheadPixels * scene.run.truth.metersPerPixel * 100) / legCm
                XCTAssertEqual(percent, try XCTUnwrap(scene.run.truth.values[.footLandingDistance]), accuracy: 0.25, scene.name)
                // The runner faces the way they travel: the nose and the toes are on the forward side.
                let nose = try XCTUnwrap(frame.position(.nose)), neck = try XCTUnwrap(frame.position(.neck))
                XCTAssertGreaterThan((nose.x - neck.x) * pass.direction.sign, 0, scene.name)
                let toe = try XCTUnwrap(frame.position(.bigToe(side)))
                XCTAssertGreaterThan((toe.x - heel.x) * pass.direction.sign, 0, scene.name)
            }
        }
    }

    /// "S3 … + = ankle ahead" (of the knee) and +y is DOWN: the ankle is below the knee, which is below the hip.
    func testS3IsPositiveWhenTheAnkleIsAheadOfTheKneeInThePicture() throws {
        for scene in try scenes(.overstrider) {
            let truth = try XCTUnwrap(scene.run.truth.values[.shankAngleAtIC])
            XCTAssertGreaterThan(truth, 12, "the overstrider reaches")
            for (frame, pass, side) in nearContacts(scene.run) {
                let hip = try XCTUnwrap(frame.position(.hip(side))), knee = try XCTUnwrap(frame.position(.knee(side)))
                let ankle = try XCTUnwrap(frame.position(.ankle(side)))
                XCTAssertGreaterThan((ankle.x - knee.x) * pass.direction.sign, 0, "\(scene.name), \(pass.direction): ankle ahead of the knee")
                XCTAssertGreaterThan(ankle.y, knee.y, "image y grows downward")
                XCTAssertGreaterThan(knee.y, hip.y)
                let degrees = atan2((ankle.x - knee.x) * pass.direction.sign, ankle.y - knee.y) * 180 / Double.pi
                XCTAssertEqual(degrees, truth, accuracy: 0.3, scene.name)
            }
        }
    }

    /// "S6 … + = forward": the shoulders are on the forward side of the hips for a forward lean and behind them
    /// for the backward-lean preset, whichever way the runner faces.
    func testS6IsPositiveWhenTheShouldersAreAheadOfTheHipsInThePicture() throws {
        let presets: [(config: SyntheticRunnerConfig, leansForward: Bool)] = [(.typical, true), (.backwardLean, false)]
        for (preset, leansForward) in presets {
            for scene in try scenes(preset) {
                let truth = try XCTUnwrap(scene.run.truth.values[.trunkLean])
                XCTAssertEqual(truth > 0, leansForward, scene.name)
                // The lean swings by `trunkLeanOscillationDegrees` peak to peak about the configured mean.
                let config = scene.run.config
                let swing = (config.trunkLeanDegrees - config.trunkLeanOscillationDegrees / 2 - 1e-6)...(config.trunkLeanDegrees + config.trunkLeanOscillationDegrees / 2 + 1e-6)
                XCTAssertTrue(swing.contains(truth), "\(scene.name): the stance mean \(truth)° lies inside the swing \(swing)")
                for pass in scene.run.truth.passes {
                    for index in stride(from: pass.firstFrameIndex + 50, to: pass.lastFrameIndex - 50, by: 97) {
                        let frame = scene.run.track.frames[index]
                        let hips = try XCTUnwrap(frame.hipMid?.position), shoulders = try XCTUnwrap(frame.shoulderMid?.position)
                        XCTAssertLessThan(shoulders.y, hips.y, "shoulders are above the hips: smaller y")
                        let lean = atan2((shoulders.x - hips.x) * pass.direction.sign, hips.y - shoulders.y) * 180 / Double.pi
                        XCTAssertEqual(lean > 0, leansForward, "\(scene.name), \(pass.direction), frame \(index): lean \(lean)°")
                        XCTAssertTrue(swing.contains(lean), "\(scene.name), frame \(index): lean \(lean)° outside \(swing)")
                    }
                }
            }
        }
    }

    /// S9: "RFS > 8°" is a heel-first landing, so a positive strike angle means the toe is HIGHER than the heel at
    /// contact (smaller image y); a forefoot landing has the heel higher.
    func testS9IsPositiveWhenTheToeIsAboveTheHeelAtContact() throws {
        let presets: [(config: SyntheticRunnerConfig, heelFirst: Bool)] = [(.typical, true), (.forefoot, false)]
        for (preset, heelFirst) in presets {
            for scene in try scenes(preset) {
                let truth = try XCTUnwrap(scene.run.truth.values[.footStrikeAngle])
                XCTAssertEqual(truth > 0, heelFirst)
                XCTAssertEqual(scene.run.truth.footStrikePattern, heelFirst ? .rearfoot : .forefoot)
                for (frame, _, side) in nearContacts(scene.run) {
                    let heel = try XCTUnwrap(frame.position(.heel(side))), toe = try XCTUnwrap(frame.position(.bigToe(side)))
                    XCTAssertEqual(toe.y < heel.y, heelFirst, "\(scene.name): toe above heel ⇔ heel-first")
                }
            }
        }
    }

    /// The same three signs through Core's own helpers with the capture's gravity vector — on a camera rolled
    /// either way, so the raw image axes are NOT the vertical. This is the computation MetricsKit is told to do
    /// ("the vertical reference comes from the CoreMotion gravity vector … not the image axes").
    func testCoreAngleHelpersWithCaptureGravityReproduceTruthSignsAndValuesOnARolledCamera() throws {
        let rolls: [Double] = [-10, 0, 10]
        for roll in rolls {
            for scene in try scenes(.overstrider, rollDegrees: roll) {
                let gravity = scene.run.capture.gravityDown
                XCTAssertEqual(gravity.length, 1, accuracy: 1e-12)
                XCTAssertEqual(gravity.x, -sin(roll * Double.pi / 180), accuracy: 1e-12, "gravityDown = (−sin roll, cos roll)")
                let legCm = try XCTUnwrap(scene.run.profile.legLengthCm)
                let contacts = nearContacts(scene.run)
                XCTAssertGreaterThanOrEqual(contacts.count, 3, scene.name)
                for (frame, pass, side) in contacts {
                    let forward = try XCTUnwrap(Angles.forwardAxis(gravityDown: gravity, direction: pass.direction))
                    let knee = try XCTUnwrap(frame.position(.knee(side))), ankle = try XCTUnwrap(frame.position(.ankle(side)))
                    let shank = try XCTUnwrap(Angles.angleFromVertical(segment: ankle - knee, gravityDown: gravity, forward: forward))
                    XCTAssertEqual(shank, try XCTUnwrap(scene.run.truth.values[.shankAngleAtIC]), accuracy: 0.3, "\(scene.name) roll \(roll)")
                    let hips = try XCTUnwrap(frame.hipMid?.position), shoulders = try XCTUnwrap(frame.shoulderMid?.position)
                    let lean = try XCTUnwrap(Angles.angleFromVertical(segment: shoulders - hips, gravityDown: gravity, forward: forward))
                    // At contact the trunk is on the upright side of its swing; the stance mean is within 2° p-p of it.
                    XCTAssertEqual(lean, try XCTUnwrap(scene.run.truth.values[.trunkLean]), accuracy: scene.run.config.trunkLeanOscillationDegrees,
                                   "\(scene.name) roll \(roll)")
                    XCTAssertGreaterThan(lean, 0, "\(scene.name) roll \(roll): a forward lean reads positive whatever the roll")
                    let heel = try XCTUnwrap(frame.position(.heel(side)))
                    let landing = 100 * ((heel - hips).dot(forward) * scene.run.truth.metersPerPixel * 100) / legCm
                    XCTAssertEqual(landing, try XCTUnwrap(scene.run.truth.values[.footLandingDistance]), accuracy: 0.25, "\(scene.name) roll \(roll)")
                    let hip = try XCTUnwrap(frame.position(.hip(side)))
                    let flexion = try XCTUnwrap(Angles.flexion(hip, vertex: knee, ankle))
                    XCTAssertEqual(flexion, try XCTUnwrap(scene.run.truth.values[.kneeFlexionAtIC]), accuracy: 0.3, "\(scene.name) roll \(roll)")
                }
            }
        }
    }

    /// On a treadmill "forward" is the way the runner FACES, and the belt carries a planted foot the other way at
    /// the entered belt speed.
    func testTreadmillBeltCarriesThePlantedFootBackwardInThePicture() throws {
        for scene in try scenes(.typical).prefix(2) {
            let run = scene.run
            let pass = try XCTUnwrap(run.truth.passes.first)
            let beltPixelsPerSecond = try XCTUnwrap(run.capture.treadmillBeltSpeedMetersPerSecond) / run.truth.metersPerPixel
            var checked = 0
            for contact in run.truth.initialContacts where contact.frameIndex + 60 < run.track.frames.count {
                // 40 ms to 60 ms after contact the heel of a heel-first landing is planted on the belt.
                let a = run.track.frames[contact.frameIndex + 40], b = run.track.frames[contact.frameIndex + 60]
                let heelA = try XCTUnwrap(a.position(.heel(contact.side))), heelB = try XCTUnwrap(b.position(.heel(contact.side)))
                let velocity = (heelB.x - heelA.x) / (b.timestamp - a.timestamp)
                XCTAssertEqual(velocity, -pass.direction.sign * beltPixelsPerSecond, accuracy: 1e-6 * beltPixelsPerSecond, scene.name)
                XCTAssertEqual(heelA.y, heelB.y, accuracy: 1e-9)
                checked += 1
            }
            XCTAssertGreaterThan(checked, 5)
            // The hips do not travel.
            let first = try XCTUnwrap(run.track.frames.first?.position(.root)), last = try XCTUnwrap(run.track.frames.last?.position(.root))
            XCTAssertEqual(first.x, last.x, accuracy: 1e-6)
        }
    }
}
