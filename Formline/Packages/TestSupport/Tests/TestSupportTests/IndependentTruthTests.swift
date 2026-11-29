import Core
import XCTest
import TestSupport      // public API only: ground truth must be checkable by a consumer of the package

/// The generator's ground truth, re-measured by a different method.
///
/// `SyntheticGroundTruth.values` is computed inside the package on the continuous model, in metres, with the
/// model's own event times. Here every value is measured again from the PIXELS of a finely sampled noise-free clip
/// (1000 fps) by `IndependentGaitMeasurement`: contacts are found from the picture (a planted sole point does not
/// move relative to the ground), and each metric is computed from the wording of spec §4.2 in image space with
/// the capture's gravity vector, the pass direction seen in the picture and the true scale.
/// The two can only agree if the model, the projection, the event times and the truth definitions are all right.
final class IndependentTruthTests: XCTestCase {
    /// Resolution of the independent method at 1000 fps: events are located to a few microseconds (0.05 ms for a
    /// flat landing), maxima and means are taken over 1 ms samples.
    private static let tolerance: [MetricID: Double] = [
        .cadence: 0.01, .footLandingDistance: 0.02, .shankAngleAtIC: 0.05, .kneeFlexionAtIC: 0.05, .peakStanceKneeFlexion: 0.005,
        .trunkLean: 0.002, .verticalOscillation: 0.002, .verticalRatio: 0.002, .groundContactTime: 0.06, .dutyFactor: 0.01,
        .footStrikeAngle: 0.03, .speed: 1e-6, .stepLength: 0.01,
    ]

    private static func scenarios() -> [(name: String, config: SyntheticRunnerConfig)] {
        func change(_ base: SyntheticRunnerConfig = .typical, _ edit: (inout SyntheticRunnerConfig) -> Void) -> SyntheticRunnerConfig {
            var config = base
            edit(&config)
            return config
        }
        return [
            ("treadmill, right side near", .typical),
            ("treadmill, left side near", change { $0.treadmillNearSide = .left }),
            ("camera rolled +6°", change { $0.cameraRollDegrees = 6 }),
            ("camera rolled −9°, left near", change { $0.cameraRollDegrees = -9; $0.treadmillNearSide = .left }),
            ("midfoot (+4°)", change { $0.footStrikeAngleDegrees = 4 }),
            ("flat landing (0°)", change { $0.footStrikeAngleDegrees = 0 }),
            ("forefoot", .forefoot), ("overstrider", .overstrider), ("stiff landing", .stiffLanding), ("bouncy", .bouncy),
            ("backward lean", .backwardLean), ("slow", .slow), ("fast", .fast),
            ("small picture, tall runner, long legs", change {
                $0.imageSize = PixelSize(width: 1280, height: 720)
                $0.runnerHeightMeters = 1.92
                $0.legLengthMetersOverride = 1.06
            }),
            ("outdoor out-and-back", change(.outdoorOutAndBack) { $0.durationSeconds = 8 }),
            ("outdoor forefoot, first pass right-to-left", change(.forefoot) {
                $0.environment = .outdoor
                $0.firstPassDirection = .rightToLeft
                $0.durationSeconds = 8
            }),
            ("outdoor, two passes the same way, rolled", change(.outdoorOutAndBack) {
                $0.alternatingDirections = false
                $0.cameraRollDegrees = 4
                $0.durationSeconds = 8
            }),
        ]
    }

    private static func fineRun(_ base: SyntheticRunnerConfig) throws -> SyntheticRun {
        var config = base
        config.fps = 1000
        if config.environment == .treadmill { config.durationSeconds = 4 }
        return try SyntheticRunner(config: config).generate()
    }

    private func fineRun(_ base: SyntheticRunnerConfig) throws -> SyntheticRun { try Self.fineRun(base) }

    /// Every scenario generated once for the whole suite (`nil` if any of them could not be generated).
    private static let generatedScenarios: [(name: String, run: SyntheticRun)]? = try? scenarios().map { ($0.name, try fineRun($0.config)) }

    private func runs() throws -> [(name: String, run: SyntheticRun)] {
        if let generated = Self.generatedScenarios { return generated }
        // Generate again so the failure carries the generator's own error.
        return try Self.scenarios().map { ($0.name, try Self.fineRun($0.config)) }
    }

    /// Spec §4.2, S1–S9 and S11: "truth is MEASURED … using the spec §4.2 definitions" — measured again here, from pixels.
    func testEveryTruthValueMatchesAnIndependentPixelMeasurementAt1000FPS() throws {
        for (name, run) in try runs() {
            let measured = IndependentGaitMeasurement(run: run).metricValues(for: run)
            for metric in MetricID.mvpSideMetrics {
                let truth = try XCTUnwrap(run.truth.values[metric], "\(name): no truth for \(metric.rawValue)")
                let mine = try XCTUnwrap(measured[metric], "\(name): \(metric.rawValue) could not be measured from the pixels")
                let tolerance = try XCTUnwrap(Self.tolerance[metric])
                XCTAssertEqual(mine, truth, accuracy: tolerance, "\(name): \(metric.rawValue) measured from pixels vs truth")
            }
            XCTAssertEqual(Set(run.truth.values.keys), Set(MetricID.mvpSideMetrics), "\(name): truth covers exactly the MVP side metrics")
        }
    }

    /// Spec §4.6.2–3: IC and TO. Every contact found in the picture is a truth event of the same foot, and every
    /// truth event away from the edges of a pass is found in the picture.
    func testTruthEventsAreTheContactsDetectedIndependentlyInThePicture() throws {
        for (name, run) in try runs() {
            let measurement = IndependentGaitMeasurement(run: run)
            func nearestTruth(_ kind: GaitEventKind, _ side: BodySide, _ time: Double) -> Double {
                run.truth.events.filter { $0.kind == kind && $0.side == side }.map { abs($0.time - time) }.min() ?? .infinity
            }
            var known = 0
            for contact in measurement.contacts {
                if let time = contact.initialContact {
                    XCTAssertLessThan(nearestTruth(.initialContact, contact.side, time), 1e-4, "\(name): \(contact.side) contact seen at \(time) s")
                    known += 1
                }
                if let time = contact.toeOff {
                    XCTAssertLessThan(nearestTruth(.toeOff, contact.side, time), 1e-4, "\(name): \(contact.side) toe-off seen at \(time) s")
                }
            }
            XCTAssertGreaterThanOrEqual(known, 8, name)
            for event in run.truth.events {
                let pass = try XCTUnwrap(run.truth.passes.first { $0.contains(frameIndex: event.frameIndex) }, "\(name): event outside every pass")
                let start = run.track.frames[pass.firstFrameIndex].timestamp
                let end = run.track.frames[pass.lastFrameIndex].timestamp
                guard event.time > start + 0.25, event.time < end - 0.25 else { continue }
                let seen = measurement.contacts.filter { $0.side == event.side }
                    .compactMap { event.kind == .initialContact ? $0.initialContact : $0.toeOff }
                    .map { abs($0 - event.time) }.min() ?? .infinity
                XCTAssertLessThan(seen, 1e-4, "\(name): truth \(event.kind) of the \(event.side) foot at \(event.time) s is not in the picture")
            }
        }
    }

    /// Contract B3: "the near side and the forward direction are PER PASS". What truth says about each pass must be
    /// what the picture shows: the hips travel that way (overground) or the nose points that way (treadmill), and
    /// the near side is the side the detector is surer about (§4.6.5).
    func testTruthPassesMatchWhatThePictureShows() throws {
        for (name, run) in try runs() {
            let seen = IndependentGaitMeasurement(run: run).passes
            XCTAssertEqual(seen.count, run.truth.passes.count, name)
            for (mine, truth) in zip(seen, run.truth.passes) {
                XCTAssertEqual(mine.frames, truth.firstFrameIndex..<(truth.lastFrameIndex + 1), name)
                XCTAssertEqual(mine.direction, truth.direction, name)
                XCTAssertEqual(mine.nearSide, truth.nearSide, name)
                // Geometry, not convention: seen from the side, someone moving (or facing) towards image-right has
                // their left side away from the camera, so the camera sees their RIGHT side.
                XCTAssertEqual(truth.nearSide, truth.direction == .leftToRight ? .right : .left, name)
            }
            XCTAssertEqual(run.capture.fingerprint.nearSide, run.truth.passes.first?.nearSide, "\(name): the fingerprint records the first pass")
            XCTAssertEqual(run.truth.passes.map(\.index), Array(run.truth.passes.indices), name)
        }
    }

    /// `contactTimeAsymmetryMs` and `footLandingAsymmetryFraction` are documented as "left minus right" with the
    /// mean unchanged. Measured per foot from the pixels.
    func testAsymmetryKnobsAreLeftMinusRightAroundTheConfiguredMean() throws {
        var config = SyntheticRunnerConfig.typical
        config.contactTimeAsymmetryMs = 16
        config.footLandingAsymmetryFraction = -0.03
        let run = try fineRun(config)
        let measurement = IndependentGaitMeasurement(run: run)
        let legCm = try XCTUnwrap(run.profile.legLengthCm)
        var contactTime: [BodySide: [Double]] = [:]
        var landing: [BodySide: [Double]] = [:]
        for contact in measurement.contacts {
            if let start = contact.initialContact, let end = contact.toeOff { contactTime[contact.side, default: []].append((end - start) * 1000) }
            if let metres = measurement.footLandingMeters(contact) { landing[contact.side, default: []].append(100 * metres * 100 / legCm) }
        }
        let median = IndependentGaitMeasurement.median
        let leftContact = try XCTUnwrap(median(contactTime[.left] ?? [])), rightContact = try XCTUnwrap(median(contactTime[.right] ?? []))
        XCTAssertEqual(leftContact - rightContact, 16, accuracy: 0.1, "left contact time minus right, ms")
        XCTAssertEqual((leftContact + rightContact) / 2, config.contactTimeMs, accuracy: 0.1)
        let leftLanding = try XCTUnwrap(median(landing[.left] ?? [])), rightLanding = try XCTUnwrap(median(landing[.right] ?? []))
        XCTAssertEqual(leftLanding - rightLanding, -3, accuracy: 0.03, "left landing distance minus right, %LL")
        XCTAssertEqual((leftLanding + rightLanding) / 2, 100 * config.footLandingFractionOfLegLength, accuracy: 0.03)
        // Truth reports the NEAR side (right, on this treadmill) for S2.
        XCTAssertEqual(try XCTUnwrap(run.truth.values[.footLandingDistance]), rightLanding, accuracy: 0.03)
        // Every spread within one foot is zero: the gait is periodic.
        for side in BodySide.allCases {
            let values = contactTime[side] ?? []
            XCTAssertLessThan((values.max() ?? 0) - (values.min() ?? 0), 0.1, "\(side) contact times")
        }
    }

    /// Spec S1: "count(IC) ÷ (t_lastIC − t_firstIC) × 60". N contacts span N − 1 steps, so the literal formula
    /// overstates cadence by N/(N − 1); truth counts step intervals and equals the configured cadence.
    func testCadenceTruthCountsStepIntervalsNotContacts() throws {
        let cadences: [Double] = [152, 170, 188]
        for cadence in cadences {
            var config = SyntheticRunnerConfig.typical
            config.cadenceSPM = cadence
            config.contactTimeMs = 230
            let run = try fineRun(config)
            let measurement = IndependentGaitMeasurement(run: run)
            let contacts = measurement.contacts.compactMap(\.initialContact).count
            let literal = try XCTUnwrap(measurement.literalSpecCadence())
            let truth = try XCTUnwrap(run.truth.values[.cadence])
            XCTAssertEqual(truth, cadence, accuracy: 1e-9)
            XCTAssertEqual(literal, cadence * Double(contacts) / Double(contacts - 1), accuracy: 0.02, "\(contacts) contacts")
            XCTAssertGreaterThan(literal - truth, 10, "the literal formula is not a usable cadence for a 4 s clip")
        }
    }
}
