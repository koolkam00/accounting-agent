import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// The decision rules of spec §4.1 / §4.2 as applied by `MetricsEngine` (accuracy is in `MetricAccuracyTests`).
final class MetricsEngineRulesTests: XCTestCase {
    private var catalog: BandsCatalog!

    override func setUpWithError() throws {
        catalog = try Fixtures.catalog()
    }

    private func typical(fps: Double = 240, seconds: Double = 6) -> SyntheticRunnerConfig {
        SyntheticRunnerConfig.typical.clip(fps: fps, seconds: seconds)
    }

    private func hasAnnotation(_ value: MetricValue?, _ annotation: MetricAnnotation) -> Bool {
        value?.annotations.contains(annotation) ?? false
    }

    // MARK: - Shape of the output

    func testOutputListsEveryMVPSideMetricOnceInCatalogOrder() throws {
        let scenario = try Scenario(typical(), catalog: catalog)
        let computed = MetricsEngine(bands: catalog).compute(scenario.input)
        XCTAssertEqual(computed.map(\.metric), MetricID.mvpSideMetrics)
        XCTAssertEqual(computed.map(\.metric.rawValue),
                       ["S1", "S2", "S3", "S4", "S5", "S6", "S7", "S7.ratio", "S8", "S8.duty", "S9", "S11", "S11.step"])
        // v1.1 metrics are not built and not listed, whatever their flags say.
        XCTAssertFalse(computed.contains { $0.metric.release != .mvp })
    }

    func testTypicalRunnerIsTypicalEverywhere() throws {
        let scenario = try Scenario(typical(), catalog: catalog)
        for metric in [MetricID.cadence, .footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion, .trunkLean,
                       .verticalOscillation, .verticalRatio, .groundContactTime, .footStrikeAngle] {
            let value = try XCTUnwrap(scenario.value(metric))
            XCTAssertEqual(value.status, .typical, metric.rawValue)
            XCTAssertEqual(value.distanceOutside, 0, metric.rawValue)
            XCTAssertTrue(value.showsStatus, metric.rawValue)
        }
        // Descriptive → not measured: duty factor, speed and step length are never judged.
        for metric in [MetricID.dutyFactor, .speed, .stepLength] {
            let value = try XCTUnwrap(scenario.value(metric))
            XCTAssertNotNil(value.value, metric.rawValue)
            XCTAssertNil(value.band, metric.rawValue)
            XCTAssertEqual(value.status, .notMeasured, metric.rawValue)
        }
        XCTAssertEqual(scenario.value(.footLandingDistance)?.band?.grades, [.b, .c])
        XCTAssertEqual(scenario.value(.cadence)?.band?.primary, ValueInterval(lower: 162, upper: 180))
        XCTAssertEqual(scenario.value(.cadence)?.band?.source, .population)
    }

    /// Core invariants: `notReported` has no number; low confidence keeps its number but gets no status, no
    /// distance and no threshold flag.
    func testInvariantsHoldAcrossVeryDifferentClips() throws {
        var configs: [SyntheticRunnerConfig] = [typical(), typical(fps: 60), typical(fps: 30), SyntheticRunnerConfig.overstrider.clip(fps: 120),
                                                SyntheticRunnerConfig.noisy.clip(fps: 240), SyntheticRunnerConfig.yawed(degrees: 20).clip(fps: 240),
                                                SyntheticRunnerConfig.typical.outdoors.clip(fps: 120, seconds: 9)]
        var noFoot = SyntheticRunnerConfig.overstrider.clip(fps: 240)
        noFoot.includeFootKeypoints = false
        configs.append(noFoot)
        for config in configs {
            let scenario = try Scenario(config, catalog: catalog)
            for value in scenario.values.values {
                XCTAssertEqual(value.metric.unit, value.metric.unit)
                switch value.confidence.tier {
                case .notReported:
                    XCTAssertNil(value.value, value.metric.rawValue)
                    XCTAssertNil(value.interval95)
                    XCTAssertEqual(value.status, .notMeasured)
                    XCTAssertEqual(value.distanceOutside, 0)
                    XCTAssertFalse(value.confidence.reasons.isEmpty, "\(value.metric.rawValue) is withheld without a reason")
                case .low:
                    XCTAssertNotNil(value.value, value.metric.rawValue)
                    XCTAssertEqual(value.status, .notMeasured, value.metric.rawValue)
                    XCTAssertEqual(value.distanceOutside, 0)
                    XCTAssertFalse(value.showsStatus)
                    for flag in [MetricAnnotation.flaggedOverstride, .reaching, .stiffLanding, .backwardLean] {
                        XCTAssertFalse(value.annotations.contains(flag), "\(value.metric.rawValue): no flag at low confidence")
                    }
                case .medium, .high:
                    XCTAssertNotNil(value.value, value.metric.rawValue)
                    XCTAssertTrue(value.value?.isFinite ?? false)
                }
                XCTAssertGreaterThanOrEqual(value.distanceOutside, 0)
                XCTAssertEqual(Set(value.confidence.reasons).count, value.confidence.reasons.count)
            }
        }
    }

    func testSameInputGivesIdenticalOutput() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.noisy.clip(fps: 240), catalog: catalog)
        let engine = MetricsEngine(bands: catalog)
        XCTAssertEqual(engine.compute(scenario.input), engine.compute(scenario.input), "bootstrap intervals are seeded")
        XCTAssertEqual(MetricsEngine.algorithmVersion, 1)
    }

    // MARK: - Median, IQR, bootstrap interval, valid step count

    /// "Per metric: median over valid steps, IQR, bootstrap 95 % interval over steps (seeded, deterministic; only
    /// with ≥ 5 valid steps — contract B6), valid step count."
    func testStepStatistics() throws {
        let noisy = try Scenario(SyntheticRunnerConfig.noisy.clip(fps: 240, seconds: 8), catalog: catalog)
        let nearSideSteps = noisy.gait.validNearSideSteps.count
        XCTAssertGreaterThanOrEqual(nearSideSteps, 8)
        for metric in [MetricID.footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion, .trunkLean,
                       .verticalOscillation, .groundContactTime, .cadence, .footStrikeAngle] {
            let value = try XCTUnwrap(noisy.value(metric))
            let number = try XCTUnwrap(value.value, metric.rawValue)
            XCTAssertGreaterThanOrEqual(value.validStepCount, 5, metric.rawValue)
            let interval = try XCTUnwrap(value.interval95, "\(metric.rawValue) has \(value.validStepCount) steps")
            XCTAssertLessThanOrEqual(interval.lower, number, metric.rawValue)
            XCTAssertGreaterThanOrEqual(interval.upper, number, metric.rawValue)
            XCTAssertNotNil(value.iqr, metric.rawValue)
        }
        // Noise makes steps differ: spread and interval are not degenerate.
        XCTAssertGreaterThan(noisy.value(.kneeFlexionAtIC)?.iqr ?? 0, 0)
        XCTAssertGreaterThan(noisy.value(.kneeFlexionAtIC)?.interval95?.width ?? 0, 0)
        // Angle metrics count near-side steps only; timing metrics count both feet.
        XCTAssertLessThanOrEqual(noisy.value(.kneeFlexionAtIC)?.validStepCount ?? .max, nearSideSteps)
        XCTAssertGreaterThan(noisy.value(.groundContactTime)?.validStepCount ?? 0, nearSideSteps)

        // A clip with fewer than 5 valid steps: value and IQR, but no interval.
        let short = try Scenario(typical(seconds: 1.3), catalog: catalog)
        for metric in [MetricID.kneeFlexionAtIC, .shankAngleAtIC, .groundContactTime, .cadence, .verticalOscillation] {
            let value = try XCTUnwrap(short.value(metric))
            XCTAssertNotNil(value.value, metric.rawValue)
            XCTAssertLessThan(value.validStepCount, 5, metric.rawValue)
            XCTAssertNil(value.interval95, "\(metric.rawValue): no interval from \(value.validStepCount) steps")
            XCTAssertTrue(value.confidence.reasons.contains(.fewSteps), metric.rawValue)
        }
    }

    func testBootstrapSeedOnlyMovesTheInterval() throws {
        let config = SyntheticRunnerConfig.noisy.clip(fps: 240, seconds: 8)
        let first = try Scenario(config, catalog: catalog, settings: .init(bootstrapSeed: 1))
        let second = try Scenario(config, catalog: catalog, settings: .init(bootstrapSeed: 2))
        XCTAssertEqual(first.number(.kneeFlexionAtIC), second.number(.kneeFlexionAtIC))
        XCTAssertEqual(first.value(.kneeFlexionAtIC)?.iqr, second.value(.kneeFlexionAtIC)?.iqr)
        XCTAssertNotNil(first.value(.kneeFlexionAtIC)?.interval95)
        XCTAssertNotNil(second.value(.kneeFlexionAtIC)?.interval95)
    }

    // MARK: - Near side only

    /// "Angle metrics use near-side steps only; far-leg steps count for cadence and timing only."
    func testAngleMetricsIgnoreTheFarLeg() throws {
        let reference = try Scenario(typical(), catalog: catalog)
        let far = BodySide.left     // treadmill default: the right side faces the camera
        XCTAssertEqual(reference.gait.passes.first?.nearSide, .right)
        // Scramble every far-leg keypoint, in both tracks.
        let scrambled = try Scenario(typical(), catalog: catalog) { input in
            func scramble(_ track: inout PoseTrack) {
                for index in track.frames.indices {
                    for joint in [JointName.knee(far), .ankle(far), .heel(far), .bigToe(far), .smallToe(far)] {
                        track.frames[index].joints[joint]?.x += Double((index * 37) % 211) - 100
                        track.frames[index].joints[joint]?.y -= Double((index * 53) % 173)
                    }
                }
            }
            scramble(&input.rawTrack)
            scramble(&input.smoothedTrack)
        }
        for metric in [MetricID.footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion, .trunkLean, .footStrikeAngle] {
            XCTAssertEqual(scrambled.number(metric), reference.number(metric), "\(metric.rawValue) must not depend on the far leg")
            XCTAssertEqual(scrambled.value(metric)?.validStepCount, reference.gait.validNearSideSteps.count, metric.rawValue)
        }
        // Timing uses both feet.
        let allSteps = reference.gait.validSteps.count
        XCTAssertEqual(reference.value(.cadence)?.validStepCount, allSteps - 1, "N contacts span N − 1 steps")
        XCTAssertEqual(scrambled.number(.cadence), reference.number(.cadence))
        XCTAssertEqual(scrambled.number(.groundContactTime), reference.number(.groundContactTime))
        XCTAssertGreaterThan(reference.value(.groundContactTime)?.validStepCount ?? 0, reference.gait.validNearSideSteps.count)
    }

    /// A step GaitKit rejected is not measured.
    func testRejectedStepsAreNotUsed() throws {
        let reference = try Scenario(typical(), catalog: catalog)
        let near = reference.gait.validNearSideSteps.count
        var gait = reference.gait
        var rejected = 0
        for index in gait.steps.indices where gait.steps[index].isNearSide && rejected < 2 {
            gait.steps[index].rejection = .lowKeypointConfidence
            rejected += 1
        }
        var input = reference.input
        input.gait = gait
        let values = MetricsEngine(bands: catalog).compute(input)
        XCTAssertEqual(values.first { $0.metric == .kneeFlexionAtIC }?.validStepCount, near - 2)
        XCTAssertEqual(values.first { $0.metric == .trunkLean }?.validStepCount, near - 2)
    }

    // MARK: - Gravity and direction, never the image axes

    /// "Vertical = along capture.gravityDown; forward = the pass's travel direction. Never the raw image axes."
    func testResultsDoNotDependOnCameraRollOrTravelDirection() throws {
        var reference = typical()
        reference.cameraRollDegrees = 0
        let level = try Scenario(reference, catalog: catalog)
        for (roll, nearSide) in [(8.0, BodySide.right), (-6.0, .right), (0.0, .left), (7.0, .left)] {
            var config = typical()
            config.cameraRollDegrees = roll
            config.treadmillNearSide = nearSide
            let tilted = try Scenario(config, catalog: catalog)
            XCTAssertEqual(tilted.gait.passes.first?.direction, nearSide == .right ? .leftToRight : .rightToLeft)
            for metric in MetricID.mvpSideMetrics {
                let expected = try XCTUnwrap(level.number(metric), metric.rawValue)
                let measured = try XCTUnwrap(tilted.number(metric), metric.rawValue)
                // Not bit-identical: the 1-€ smoother works per image coordinate, so it is not exactly rotation-invariant.
                XCTAssertEqual(measured, expected, accuracy: 0.25, "\(metric.rawValue) at roll \(roll)°, \(nearSide) side near")
                XCTAssertEqual(tilted.tier(metric), level.tier(metric), metric.rawValue)
            }
        }
    }

    /// If the image axes were used instead of gravity, an 8° roll would shift the trunk lean by 8°.
    func testGravityIsWhatMakesATiltedPhoneHarmless() throws {
        var config = typical()
        config.cameraRollDegrees = 8
        let correct = try Scenario(config, catalog: catalog)
        let trunkError = try XCTUnwrap(correct.error(.trunkLean))
        XCTAssertLessThan(abs(trunkError), 0.2)
        let imageAxes = try Scenario(config, catalog: catalog) { input in
            input.capture.gravityDown = .imageDown
        }
        let wrong = try XCTUnwrap(imageAxes.error(.trunkLean))
        XCTAssertGreaterThan(abs(wrong), 6, "this is the error the gravity vector removes")
        // Knee flexion is a joint angle: it does not care.
        XCTAssertEqual(try XCTUnwrap(imageAxes.number(.kneeFlexionAtIC)), try XCTUnwrap(correct.number(.kneeFlexionAtIC)), accuracy: 1e-9)
    }

    /// Bounce survives a residual tilt overground, because hip-height drift within a pass is removed.
    func testVerticalOscillationIsDetrendedPerPass() throws {
        var config = SyntheticRunnerConfig.typical.outdoors.clip(fps: 240, seconds: 9)
        config.cameraRollDegrees = 3
        let tilted = try Scenario(config, catalog: catalog) { input in
            input.capture.gravityDown = .imageDown      // a 3° error in the vertical reference
            input.capture.hasMeasuredGravity = false
        }
        // Without detrending, 3° over a 1.16 m step would add about 6 cm to an 8 cm bounce.
        XCTAssertLessThan(abs(try XCTUnwrap(tilted.error(.verticalOscillation))), 0.65)
    }

    // MARK: - Statuses and threshold flags on the presets

    /// S2 "10–25 %LL; > 30 % flagged", S3 "> 12° reaching", S1 against the speed band.
    func testOverstriderIsFlagged() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.overstrider.clip(fps: 240), catalog: catalog)
        let landing = try XCTUnwrap(scenario.value(.footLandingDistance))
        XCTAssertGreaterThan(try XCTUnwrap(landing.value), 30)
        XCTAssertEqual(landing.status, .outside)
        XCTAssertTrue(landing.annotations.contains(.flaggedOverstride))
        XCTAssertEqual(landing.distanceOutside, (try XCTUnwrap(landing.value) - 25) / 15, accuracy: 1e-9)
        let centimeters = try XCTUnwrap(landing.secondaryValue)
        XCTAssertEqual(centimeters, try XCTUnwrap(landing.value) * 0.53 * 175 / 100, accuracy: 1e-9, "cm = %LL × leg length (0.53 × height)")
        let shank = try XCTUnwrap(scenario.value(.shankAngleAtIC))
        XCTAssertGreaterThan(try XCTUnwrap(shank.value), 12)
        XCTAssertTrue(shank.annotations.contains(.reaching))
        XCTAssertEqual(shank.status, .outside)
        let cadence = try XCTUnwrap(scenario.value(.cadence))
        XCTAssertEqual(try XCTUnwrap(cadence.value), 156, accuracy: 0.05)
        XCTAssertEqual(cadence.status, .outside, "156 spm is 6 below the 162–180 band at 3.3 m/s: a third of its width")
        XCTAssertEqual(cadence.distanceOutside, 6.0 / 18.0, accuracy: 0.01)
    }

    /// S6 "3–12° (B); backward → watch".
    func testBackwardLeanIsWatch() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.backwardLean.clip(fps: 240), catalog: catalog)
        let lean = try XCTUnwrap(scenario.value(.trunkLean))
        XCTAssertLessThan(try XCTUnwrap(lean.value), 0)
        XCTAssertEqual(lean.status, .watch)
        XCTAssertTrue(lean.annotations.contains(.backwardLean))
        XCTAssertGreaterThan(lean.distanceOutside, 0.25, "further than a quarter width below the band, and still only watch")
    }

    func testBouncyRunnerIsOutsideTheBounceBand() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.bouncy.clip(fps: 240), catalog: catalog)
        XCTAssertEqual(scenario.value(.verticalOscillation)?.status, .outside)
        XCTAssertEqual(scenario.value(.verticalOscillation)?.band?.grades, [.c])
    }

    /// Threshold flags at their exact thresholds: S2 "> 30 % flagged", S3 "> 12° reaching", S4 "< 8° stiff",
    /// S6 backward. Fed with fixed per-step values so the thresholds are hit exactly.
    func testThresholdFlagsAtTheirExactThresholds() throws {
        let input = try Scenario(typical(seconds: 3), catalog: catalog).input
        func value(_ metric: MetricID, _ number: Double) throws -> MetricValue {
            let stub = StubCalculator(samples: [metric: [Double](repeating: number, count: 8)])
            let engine = MetricsEngine(bands: catalog, calculators: [stub])
            return try XCTUnwrap(engine.compute(input).first { $0.metric == metric })
        }
        XCTAssertFalse(try value(.footLandingDistance, 30).annotations.contains(.flaggedOverstride), "exactly 30 is not above 30")
        XCTAssertTrue(try value(.footLandingDistance, 30.01).annotations.contains(.flaggedOverstride))
        XCTAssertFalse(try value(.shankAngleAtIC, 12).annotations.contains(.reaching))
        XCTAssertTrue(try value(.shankAngleAtIC, 12.01).annotations.contains(.reaching))
        XCTAssertFalse(try value(.kneeFlexionAtIC, 8).annotations.contains(.stiffLanding))
        XCTAssertTrue(try value(.kneeFlexionAtIC, 7.99).annotations.contains(.stiffLanding))
        XCTAssertEqual(try value(.kneeFlexionAtIC, 7.99).status, .watch, "2.01° below a band 15° wide")
        XCTAssertEqual(try value(.kneeFlexionAtIC, 6).status, .outside)
        XCTAssertFalse(try value(.trunkLean, 0).annotations.contains(.backwardLean))
        XCTAssertTrue(try value(.trunkLean, -0.01).annotations.contains(.backwardLean))
        XCTAssertEqual(try value(.trunkLean, -0.01).status, .watch)
        // The foot strike pattern at its thresholds: "RFS > 8°, MFS −1.6…8°, FFS < −1.6°".
        XCTAssertTrue(try value(.footStrikeAngle, 8.01).annotations.contains(.footStrike(.rearfoot)))
        XCTAssertTrue(try value(.footStrikeAngle, 8).annotations.contains(.footStrike(.midfoot)))
        XCTAssertTrue(try value(.footStrikeAngle, -1.6).annotations.contains(.footStrike(.midfoot)))
        XCTAssertTrue(try value(.footStrikeAngle, -1.61).annotations.contains(.footStrike(.forefoot)))
    }

    // MARK: - Speed-aware bands, speed unknown

    func testBandsFollowSpeed() throws {
        let fast = try Scenario(SyntheticRunnerConfig.fast.clip(fps: 240), catalog: catalog)
        XCTAssertEqual(fast.value(.cadence)?.band?.primary, ValueInterval(lower: 178, upper: 196))
        XCTAssertEqual(fast.value(.groundContactTime)?.band?.primary, ValueInterval(lower: 175, upper: 215))
        XCTAssertEqual(fast.value(.cadence)?.status, .typical)
        XCTAssertFalse(hasAnnotation(fast.value(.cadence), .defaultSpeedBand))
        // Outdoors the band follows the speed measured from hip travel.
        let outdoor = try Scenario(SyntheticRunnerConfig.typical(speed: 4.0).outdoors.clip(fps: 120, seconds: 8), catalog: catalog)
        XCTAssertEqual(try XCTUnwrap(outdoor.number(.speed)), 4.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(outdoor.value(.cadence)?.band?.primary.lower), 170, accuracy: 0.2)
    }

    /// "If speed is unknown, use the 3.3 m/s row and add the speedUnknown reason" (+ `.defaultSpeedBand`).
    func testUnknownSpeedUsesTheDefaultRowAndSaysSo() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.fast.clip(fps: 240), catalog: catalog) { input in
            input.capture.treadmillBeltSpeedMetersPerSecond = nil
        }
        for metric in [MetricID.cadence, .groundContactTime] {
            let value = try XCTUnwrap(scenario.value(metric))
            XCTAssertNotNil(value.value, metric.rawValue)
            XCTAssertTrue(value.annotations.contains(.defaultSpeedBand), metric.rawValue)
            XCTAssertTrue(value.confidence.reasons.contains(.speedUnknown), metric.rawValue)
            XCTAssertEqual(value.confidence.tier, .high, "the measurement itself is as good as before")
        }
        XCTAssertEqual(scenario.value(.cadence)?.band?.primary, ValueInterval(lower: 162, upper: 180))
        XCTAssertEqual(scenario.value(.groundContactTime)?.band?.primary, ValueInterval(lower: 225, upper: 275))
        // Bands that do not depend on speed carry no such note.
        XCTAssertFalse(hasAnnotation(scenario.value(.kneeFlexionAtIC), .defaultSpeedBand))
        XCTAssertFalse(scenario.reasons(.kneeFlexionAtIC).contains(.speedUnknown))
        // Speed itself, and everything computed from it, is not reported.
        for metric in [MetricID.speed, .stepLength, .verticalRatio] {
            let value = try XCTUnwrap(scenario.value(metric))
            XCTAssertNil(value.value, metric.rawValue)
            XCTAssertTrue(value.confidence.reasons.contains(.speedUnknown), metric.rawValue)
        }
        XCTAssertNotNil(scenario.number(.verticalOscillation), "bounce in cm does not need speed")
    }

    // MARK: - Speed (S11)

    func testSpeedSourcesAndCeilings() throws {
        // Treadmill: the entered belt speed, exactly; high.
        let treadmill = try Scenario(typical(), catalog: catalog)
        XCTAssertEqual(treadmill.number(.speed), 3.3)
        XCTAssertEqual(treadmill.tier(.speed), .high)
        XCTAssertEqual(treadmill.tier(.stepLength), .high)
        XCTAssertEqual(try XCTUnwrap(treadmill.number(.stepLength)), 100 * 3.3 / (170.0 / 60), accuracy: 0.01, "speed ÷ (cadence / 60)")
        // Overground: measured from hip travel; medium at best, and so is everything computed from it.
        let outdoor = try Scenario(SyntheticRunnerConfig.typical.outdoors.clip(fps: 240, seconds: 9), catalog: catalog)
        XCTAssertEqual(try XCTUnwrap(outdoor.number(.speed)), 3.3, accuracy: 0.01)
        XCTAssertEqual(outdoor.tier(.speed), .medium)
        XCTAssertEqual(outdoor.tier(.stepLength), .medium)
        XCTAssertEqual(outdoor.tier(.verticalRatio), .medium)
        XCTAssertEqual(outdoor.value(.speed)?.confidence.uncappedTier, .high)
        // A speed GaitKit already attached wins over our own measurement, so the two can never disagree.
        let supplied = try Scenario(SyntheticRunnerConfig.typical.outdoors.clip(fps: 240, seconds: 9), catalog: catalog) { input in
            input.gait.speedMetersPerSecond = 3.21
            input.gait.speedSource = .overgroundTracked
        }
        XCTAssertEqual(supplied.number(.speed), 3.21)
    }

    // MARK: - Scale

    /// "S7 needs scale; no scale → notReported with scaleUncertain."
    func testNoScale() throws {
        let treadmill = try Scenario(typical(), catalog: catalog, scaleMethod: nil)
        for metric in [MetricID.verticalOscillation, .verticalRatio, .footLandingDistance] {
            let value = try XCTUnwrap(treadmill.value(metric))
            XCTAssertNil(value.value, metric.rawValue)
            XCTAssertEqual(value.confidence.tier, .notReported)
            XCTAssertEqual(value.confidence.reasons, [.scaleUncertain], metric.rawValue)
        }
        // Angles and timing do not need the scale; neither does an entered belt speed.
        for metric in [MetricID.cadence, .shankAngleAtIC, .kneeFlexionAtIC, .trunkLean, .groundContactTime, .speed, .stepLength] {
            XCTAssertNotNil(treadmill.number(metric), metric.rawValue)
            XCTAssertFalse(treadmill.reasons(metric).contains(.scaleUncertain), metric.rawValue)
        }
        // Outdoors, no scale also means no speed.
        let outdoor = try Scenario(SyntheticRunnerConfig.typical.outdoors.clip(fps: 120, seconds: 9), catalog: catalog, scaleMethod: nil)
        XCTAssertNil(outdoor.number(.speed))
        XCTAssertTrue(outdoor.reasons(.speed).contains(.scaleUncertain))
        XCTAssertTrue(outdoor.value(.cadence)?.annotations.contains(.defaultSpeedBand) ?? false)
    }

    /// A scale from the leg-length fallback is uncertain: the metrics that need it drop one tier.
    func testScaleFromTheLegLengthFallbackDowngrades() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.typical.outdoors.clip(fps: 240, seconds: 9), catalog: catalog, scaleMethod: .legLengthFallback)
        for metric in [MetricID.footLandingDistance, .verticalOscillation, .verticalRatio, .speed, .stepLength] {
            let value = try XCTUnwrap(scenario.value(metric))
            XCTAssertNotNil(value.value, metric.rawValue)
            XCTAssertEqual(value.confidence.tier, .low, metric.rawValue)
            XCTAssertTrue(value.confidence.reasons.contains(.scaleUncertain), metric.rawValue)
        }
        XCTAssertEqual(scenario.tier(.kneeFlexionAtIC), .high)
    }

    // MARK: - Imported clips, unknown gravity, perpendicularity

    func testImportedClipAndUnknownGravity() throws {
        let scenario = try Scenario(typical(), catalog: catalog) { input in
            input.capture.isImported = true
            input.capture.hasMeasuredGravity = false
        }
        XCTAssertEqual(scenario.tier(.cadence), .medium)
        XCTAssertEqual(scenario.reasons(.cadence), [.importedClip])
        XCTAssertEqual(scenario.tier(.kneeFlexionAtIC), .medium)
        XCTAssertEqual(scenario.tier(.shankAngleAtIC), .low, "imported caps at medium, unknown gravity lowers one more tier")
        XCTAssertEqual(Set(scenario.reasons(.shankAngleAtIC)), [.importedClip, .gravityUnknown])
        XCTAssertEqual(scenario.tier(.trunkLean), .low)
        XCTAssertEqual(scenario.tier(.footLandingDistance), .low)
        XCTAssertEqual(scenario.tier(.footStrikeAngle), .low)
        XCTAssertEqual(scenario.value(.trunkLean)?.status, .notMeasured)
    }

    /// S2 "downgrade on perpendicularity".
    func testYawedCameraDowngradesFootLanding() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.yawed(degrees: 12).clip(fps: 240), catalog: catalog)
        XCTAssertEqual(scenario.tier(.footLandingDistance), .low)
        XCTAssertTrue(scenario.reasons(.footLandingDistance).contains(.poorPerpendicularity))
        XCTAssertEqual(scenario.value(.footLandingDistance)?.status, .notMeasured)
        // The downgrade is honest: at 12° of yaw the reading really is off by more than its MDC of 3 %LL.
        XCTAssertGreaterThan(abs(try XCTUnwrap(scenario.error(.footLandingDistance))), 3)
    }

    // MARK: - Personal baseline

    /// "After 3 comparable sessions, a metric's primary band becomes the runner's rolling band. The population
    /// band becomes secondary."
    func testPersonalBaselineBecomesThePrimaryBand() throws {
        let baseline = PersonalBaseline(comparableSessionCount: 4, entries: [
            .cadence: .init(band: ValueInterval(lower: 164, upper: 168), median: 166, iqr: 1.3, sessionCount: 4),
            .footStrikeAngle: .init(band: ValueInterval(lower: 0, upper: 1), median: 0.5, iqr: 0.3, sessionCount: 4),
            .speed: .init(band: ValueInterval(lower: 1, upper: 2), median: 1.5, iqr: 0.3, sessionCount: 4),
        ])
        let scenario = try Scenario(typical(), catalog: catalog) { $0.baseline = baseline }
        let cadence = try XCTUnwrap(scenario.value(.cadence))
        XCTAssertEqual(cadence.band?.source, .personal)
        XCTAssertEqual(cadence.band?.primary, ValueInterval(lower: 164, upper: 168))
        XCTAssertEqual(cadence.band?.secondary, ValueInterval(lower: 162, upper: 180), "the population band becomes secondary")
        XCTAssertEqual(cadence.band?.grades, [.c])
        // 170 spm is 2 above a band 4 wide: half a width → outside, judged against the runner's own band.
        XCTAssertEqual(cadence.status, .outside)
        XCTAssertEqual(cadence.distanceOutside, 0.5, accuracy: 0.02)
        // Metrics without a personal entry keep the population band.
        XCTAssertEqual(scenario.value(.kneeFlexionAtIC)?.band?.source, .population)
        XCTAssertNil(scenario.value(.kneeFlexionAtIC)?.band?.secondary)
        // S9 stays "always typical" and descriptive metrics stay unjudged, whatever the baseline holds.
        XCTAssertEqual(scenario.value(.footStrikeAngle)?.status, .typical)
        XCTAssertNil(scenario.value(.footStrikeAngle)?.band)
        XCTAssertEqual(scenario.value(.speed)?.status, .notMeasured)
        XCTAssertNil(scenario.value(.speed)?.band)
    }
}
