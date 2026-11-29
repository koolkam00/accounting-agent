import Core
import XCTest
@testable import TestSupport

/// Ground truth: exact events, values measured on the model by the spec §4.2 definitions, presets that move
/// their target metric out of its band.
final class SyntheticGroundTruthTests: XCTestCase {
    // Spec §4 seed bands at 3.3 m/s.
    private let cadenceBand = 162.0...180.0
    private let landingBand = 10.0...25.0
    private let shankBand = 0.0...8.0
    private let kneeAtContactBand = 10.0...25.0
    private let peakKneeBand = 35.0...50.0
    private let trunkBand = 3.0...12.0
    private let oscillationBand = 6.0...10.0
    private let contactTimeBand = 225.0...275.0

    // MARK: Events

    /// Guarantee: "truth events alternate feet and satisfy TO − IC = configured contact time".
    func testEventsAlternateFeetAndContactTimeIsExactlyTheConfiguredOne() throws {
        for (name, preset) in Runs.presets {
            let config = Runs.short(preset, seconds: preset.environment == .outdoor ? 9 : 4)
            let run = try Runs.generate(config)
            XCTAssertEqual(run.truth.events, run.truth.events.sorted { $0.time < $1.time }, "\(name): events are in time order")
            for pass in run.truth.passes {
                let contacts = run.truth.events(.initialContact).filter { pass.contains(frameIndex: $0.frameIndex) }
                XCTAssertGreaterThanOrEqual(contacts.count, 6, "\(name): pass \(pass.index) has enough steps for S1")
                for (current, next) in zip(contacts, contacts.dropFirst()) {
                    XCTAssertEqual(next.side, current.side.opposite, "\(name): consecutive contacts alternate feet")
                    XCTAssertEqual(next.time - current.time, 60 / config.cadenceSPM, accuracy: 1e-9, "\(name): step time")
                }
            }
            let stances = run.truth.stances()
            XCTAssertGreaterThan(stances.count, 8, name)
            for (contact, toeOff) in stances {
                XCTAssertEqual(toeOff.time - contact.time, config.contactTimeMs / 1000, accuracy: 1e-9, "\(name): TO − IC")
                XCTAssertEqual(toeOff.side, contact.side)
            }
            XCTAssertTrue(run.truth.events.allSatisfy { $0.keypointConfidence == 1 })
        }
    }

    func testContactTimeAsymmetryGivesEachFootItsOwnContactTime() throws {
        var config = Runs.short(.typical)
        config.contactTimeAsymmetryMs = 20        // left − right
        let run = try Runs.generate(config)
        for (contact, toeOff) in run.truth.stances() {
            let expected = contact.side == .left ? 0.260 : 0.240
            XCTAssertEqual(toeOff.time - contact.time, expected, accuracy: 1e-9)
        }
        // The mean contact time and the cadence are unchanged.
        XCTAssertEqual(try XCTUnwrap(run.truth.values[.groundContactTime]), 250, accuracy: 10.01)
        XCTAssertEqual(try XCTUnwrap(run.truth.values[.cadence]), 170, accuracy: 0.6)
    }

    func testLandingAsymmetryShowsUpOnTheNearSideOfEachPass() throws {
        var config = Runs.short(.outdoorOutAndBack, seconds: 9)
        config.footLandingAsymmetryFraction = 0.04      // left lands 4 %LL further ahead than right
        let model = try Runs.model(config)
        let legLength = config.legLengthMeters
        for (side, expected) in [(BodySide.left, 17.0), (BodySide.right, 13.0)] {
            let time = model.timing.initialContact(side, index: 1)
            let leg = model.leg(side, at: time)
            XCTAssertEqual((leg.foot.heel.x - leg.hip.x) / legLength * 100, expected, accuracy: 1e-6)
        }
        // Pooled truth mixes right-near steps (pass 0) and left-near steps (pass 1).
        let run = try Runs.generate(config)
        XCTAssertInBand(run.truth.values[.footLandingDistance], 13.0...17.0, "S2 between the two sides")
    }

    /// Event times are the model's exact times, not frame times; `frameIndex` is the nearest delivered frame.
    func testEventTimesAreNotFrameQuantisedAndFrameIndexIsTheNearestFrame() throws {
        let config = Runs.short(.typical, seconds: 4, fps: 60)
        let run = try Runs.generate(config)
        var offGrid = 0
        for event in run.truth.events {
            let frame = run.track.frames[event.frameIndex]
            XCTAssertLessThanOrEqual(abs(frame.timestamp - event.time), 0.5 / config.fps + 1e-9)
            if abs(frame.timestamp - event.time) > 1e-4 { offGrid += 1 }
        }
        XCTAssertGreaterThan(offGrid, run.truth.events.count / 2, "exact times fall between frames")
        // The same gait at another frame rate has exactly the same event times.
        let fine = try Runs.generate(Runs.short(.typical, seconds: 4, fps: 240))
        // (Compared up to the last frame both clips contain: the 240 fps clip ends a few milliseconds later.)
        let shared = { (events: [GaitEvent]) in events.filter { $0.time < 3.9 } }
        XCTAssertEqual(shared(run.truth.events).map(\.time), shared(fine.truth.events).map(\.time))
        XCTAssertEqual(shared(run.truth.events).map(\.side), shared(fine.truth.events).map(\.side))
        XCTAssertEqual(shared(run.truth.events).map(\.kind), shared(fine.truth.events).map(\.kind))
    }

    func testFirstLeftContactIsAtTheConfiguredStridePhase() throws {
        var config = Runs.short(.typical)
        config.stridePhaseOffset = 0.25
        let run = try Runs.generate(config)
        let firstLeft = try XCTUnwrap(run.truth.events(.initialContact, side: .left).first)
        XCTAssertEqual(firstLeft.time, 0.25 * 2 * 60 / 170, accuracy: 1e-12)
    }

    // MARK: Values

    /// Guarantee: "default truth inside the typical bands" for 3.3 m/s.
    func testDefaultRunnerIsInsideEveryTypicalBand() throws {
        let run = try Runs.generate(SyntheticRunnerConfig())
        let truth = run.truth.values
        XCTAssertInBand(truth[.cadence], cadenceBand, "S1 cadence")
        XCTAssertInBand(truth[.footLandingDistance], landingBand, "S2 landing distance")
        XCTAssertInBand(truth[.shankAngleAtIC], shankBand, "S3 shank angle")
        XCTAssertInBand(truth[.kneeFlexionAtIC], kneeAtContactBand, "S4 knee flexion at contact")
        XCTAssertInBand(truth[.peakStanceKneeFlexion], peakKneeBand, "S5 peak stance knee flexion")
        XCTAssertInBand(truth[.trunkLean], trunkBand, "S6 trunk lean")
        XCTAssertInBand(truth[.verticalOscillation], oscillationBand, "S7 vertical oscillation")
        XCTAssertInBand(truth[.verticalRatio], oscillationBand, "S7 vertical ratio")
        XCTAssertInBand(truth[.groundContactTime], contactTimeBand, "S8 contact time")
        XCTAssertEqual(run.truth.footStrikePattern, .rearfoot)
        XCTAssertEqual(try XCTUnwrap(truth[.speed]), 3.3, accuracy: 1e-12)
        // Every MVP side metric has a true value.
        for metric in MetricID.mvpSideMetrics {
            XCTAssertNotNil(truth[metric], "\(metric.rawValue) has no ground truth")
        }
    }

    /// The targets the model can hit exactly are hit exactly; the rest are measured, not assumed.
    func testExactlyAchievableTargetsAreAchieved() throws {
        for (name, preset) in Runs.presets {
            let config = Runs.short(preset, seconds: preset.environment == .outdoor ? 9 : 4)
            let truth = try Runs.generate(config).truth.values
            XCTAssertEqual(try XCTUnwrap(truth[.cadence]), config.cadenceSPM, accuracy: 1e-6, "\(name) S1")
            XCTAssertEqual(try XCTUnwrap(truth[.footLandingDistance]), config.footLandingFractionOfLegLength * 100, accuracy: 1e-6, "\(name) S2")
            XCTAssertEqual(try XCTUnwrap(truth[.kneeFlexionAtIC]), config.kneeFlexionAtICDegrees, accuracy: 1e-6, "\(name) S4")
            XCTAssertEqual(try XCTUnwrap(truth[.verticalOscillation]), config.verticalOscillationCm, accuracy: 1e-6, "\(name) S7")
            XCTAssertEqual(try XCTUnwrap(truth[.groundContactTime]), config.contactTimeMs, accuracy: 1e-6, "\(name) S8")
            XCTAssertEqual(try XCTUnwrap(truth[.footStrikeAngle]), config.footStrikeAngleDegrees, accuracy: 1e-6, "\(name) S9")
            XCTAssertEqual(try XCTUnwrap(truth[.speed]), config.speedMetersPerSecond, accuracy: 1e-9, "\(name) S11")
            // Derived quantities follow their definitions.
            let stepLength = config.speedMetersPerSecond / (config.cadenceSPM / 60) * 100
            XCTAssertEqual(try XCTUnwrap(truth[.stepLength]), stepLength, accuracy: 1e-6, "\(name) step length")
            XCTAssertEqual(try XCTUnwrap(truth[.verticalRatio]), config.verticalOscillationCm / stepLength * 100, accuracy: 1e-6, "\(name) ratio")
            XCTAssertEqual(try XCTUnwrap(truth[.dutyFactor]), config.contactTimeMs / 1000 / (120 / config.cadenceSPM) * 100, accuracy: 1e-6, "\(name) duty")
            // Trunk lean: the mean over stance is within the oscillation of the configured mean.
            XCTAssertEqual(try XCTUnwrap(truth[.trunkLean]), config.trunkLeanDegrees, accuracy: config.trunkLeanOscillationDegrees / 2 + 1e-9, "\(name) S6")
        }
    }

    /// Peak stance knee flexion is steered, within limits: reachable targets are met, unreachable ones are clamped.
    func testPeakStanceKneeFlexionTargetIsMetWhenReachable() throws {
        var config = Runs.short(.typical)
        config.peakStanceKneeFlexionDegrees = 43
        XCTAssertEqual(try XCTUnwrap(try Runs.generate(config).truth.values[.peakStanceKneeFlexion]), 43, accuracy: 0.02)
        config.peakStanceKneeFlexionDegrees = 45.5
        XCTAssertEqual(try XCTUnwrap(try Runs.generate(config).truth.values[.peakStanceKneeFlexion]), 45.5, accuracy: 0.02)
        config.peakStanceKneeFlexionDegrees = 20
        let low = try XCTUnwrap(try Runs.generate(config).truth.values[.peakStanceKneeFlexion])
        config.peakStanceKneeFlexionDegrees = 80
        let high = try XCTUnwrap(try Runs.generate(config).truth.values[.peakStanceKneeFlexion])
        XCTAssertGreaterThan(low, 20, "an unreachable target is clamped, and the truth says so")
        XCTAssertLessThan(high, 80)
        XCTAssertGreaterThan(high - low, 3, "the pelvis shape gives a few degrees of authority")
    }

    /// The truth is the runner's mechanics: it does not depend on how the clip was filmed or degraded.
    func testTruthValuesDoNotDependOnCameraFrameRateOrNoise() throws {
        let reference = try Runs.generate(Runs.short(.typical)).truth
        var filmed = Runs.short(.noisy, seconds: 4, fps: 60)
        filmed.cameraYawDegrees = 14
        filmed.cameraRollDegrees = -4
        filmed.imageSize = PixelSize(width: 1280, height: 720)
        filmed.treadmillNearSide = .left
        let other = try Runs.generate(filmed).truth
        for (metric, value) in reference.values {
            XCTAssertEqual(try XCTUnwrap(other.values[metric]), value, accuracy: 1e-9, metric.rawValue)
        }
        XCTAssertEqual(other.events.filter { $0.time < 3.9 }.map(\.time), reference.events.filter { $0.time < 3.9 }.map(\.time))
    }

    // MARK: Presets

    /// Guarantee: "each preset moves its target metric out of the band in the right direction".
    func testOverstriderReachesAheadWithLowCadence() throws {
        let truth = try Runs.generate(Runs.short(.overstrider)).truth.values
        XCTAssertGreaterThan(try XCTUnwrap(truth[.footLandingDistance]), 30, "S2 > 30 %LL is flagged")
        XCTAssertGreaterThan(try XCTUnwrap(truth[.shankAngleAtIC]), 12, "S3 > 12° is 'reaching'")
        XCTAssertLessThan(try XCTUnwrap(truth[.cadence]), cadenceBand.lowerBound)
        XCTAssertInBand(truth[.kneeFlexionAtIC], kneeAtContactBand, "S4 stays typical")
        XCTAssertInBand(truth[.verticalOscillation], oscillationBand, "S7 stays typical")
        XCTAssertInBand(truth[.groundContactTime], contactTimeBand, "S8 stays typical")
    }

    func testBouncyHasLargeVerticalOscillation() throws {
        let truth = try Runs.generate(Runs.short(.bouncy)).truth.values
        XCTAssertEqual(try XCTUnwrap(truth[.verticalOscillation]), 12, accuracy: 0.01)
        XCTAssertGreaterThan(try XCTUnwrap(truth[.verticalOscillation]), oscillationBand.upperBound)
        XCTAssertGreaterThan(try XCTUnwrap(truth[.verticalRatio]), 10)
        for (metric, band) in [(MetricID.cadence, cadenceBand), (.footLandingDistance, landingBand), (.shankAngleAtIC, shankBand),
                               (.kneeFlexionAtIC, kneeAtContactBand), (.peakStanceKneeFlexion, peakKneeBand), (.trunkLean, trunkBand),
                               (.groundContactTime, contactTimeBand)] {
            XCTAssertInBand(truth[metric], band, "bouncy: \(metric.rawValue) stays typical")
        }
    }

    func testStiffLandingHasAnAlmostStraightKneeAtContact() throws {
        let truth = try Runs.generate(Runs.short(.stiffLanding)).truth.values
        XCTAssertLessThan(try XCTUnwrap(truth[.kneeFlexionAtIC]), 8, "S4 < 8° is 'stiff'")
        for (metric, band) in [(MetricID.cadence, cadenceBand), (.footLandingDistance, landingBand), (.shankAngleAtIC, shankBand),
                               (.peakStanceKneeFlexion, peakKneeBand), (.trunkLean, trunkBand), (.verticalOscillation, oscillationBand),
                               (.verticalRatio, oscillationBand), (.groundContactTime, contactTimeBand)] {
            XCTAssertInBand(truth[metric], band, "stiffLanding: \(metric.rawValue) stays typical")
        }
    }

    func testForefootLandsToeFirst() throws {
        let run = try Runs.generate(Runs.short(.forefoot))
        XCTAssertLessThan(try XCTUnwrap(run.truth.values[.footStrikeAngle]), -1.6)
        XCTAssertEqual(run.truth.footStrikePattern, .forefoot)
        for (metric, band) in [(MetricID.cadence, cadenceBand), (.footLandingDistance, landingBand), (.shankAngleAtIC, shankBand),
                               (.kneeFlexionAtIC, kneeAtContactBand), (.peakStanceKneeFlexion, peakKneeBand), (.trunkLean, trunkBand),
                               (.verticalOscillation, oscillationBand), (.groundContactTime, contactTimeBand)] {
            XCTAssertInBand(run.truth.values[metric], band, "forefoot: \(metric.rawValue) stays typical")
        }
    }

    func testBackwardLeanIsNegativeTrunkLean() throws {
        let truth = try Runs.generate(Runs.short(.backwardLean)).truth.values
        XCTAssertLessThan(try XCTUnwrap(truth[.trunkLean]), 0, "backward")
        XCTAssertLessThan(try XCTUnwrap(truth[.trunkLean]), trunkBand.lowerBound)
        XCTAssertInBand(truth[.peakStanceKneeFlexion], peakKneeBand, "S5 stays typical")
    }

    /// Slow, fast and treadmill presets sit in the middle of the spec's speed-aware cadence and contact-time bands.
    func testSpeedPresetsAreTypicalForTheirSpeed() throws {
        let cases: [(SyntheticRunnerConfig, Double, ClosedRange<Double>, ClosedRange<Double>)] = [
            (.slow, 2.5, 155...172, 260...310), (.typical, 3.3, 162...180, 225...275),
            (.treadmill(beltSpeed: 4.0), 4.0, 170...188, 200...245), (.fast, 5.0, 178...196, 175...215),
        ]
        for (preset, speed, cadence, contact) in cases {
            let run = try Runs.generate(Runs.short(preset))
            XCTAssertEqual(try XCTUnwrap(run.truth.values[.speed]), speed, accuracy: 1e-12)
            XCTAssertEqual(run.capture.treadmillBeltSpeedMetersPerSecond, speed)
            XCTAssertInBand(run.truth.values[.cadence], cadence, "cadence band at \(speed) m/s")
            XCTAssertInBand(run.truth.values[.groundContactTime], contact, "contact-time band at \(speed) m/s")
            XCTAssertInBand(run.truth.values[.footLandingDistance], landingBand, "S2 at \(speed) m/s")
            XCTAssertInBand(run.truth.values[.shankAngleAtIC], shankBand, "S3 at \(speed) m/s")
            XCTAssertInBand(run.truth.values[.kneeFlexionAtIC], kneeAtContactBand, "S4 at \(speed) m/s")
            XCTAssertInBand(run.truth.values[.peakStanceKneeFlexion], peakKneeBand, "S5 at \(speed) m/s")
        }
    }

    func testEveryPresetGeneratesAtEveryFrameRateTier() throws {
        for (name, preset) in Runs.presets {
            for fps in [30.0, 60, 120, 240] {
                let run = try Runs.generate(Runs.short(preset, seconds: preset.environment == .outdoor ? 9 : 2, fps: fps))
                XCTAssertFalse(run.track.frames.isEmpty, "\(name) @ \(fps)")
                XCTAssertEqual(run.track.nominalFPS, fps)
                XCTAssertEqual(run.capture.fpsTier, FPSTier(fps: fps))
            }
        }
    }
}
