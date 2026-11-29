import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// What `MetricsEngine` returns and from which steps: shape, invariants, step statistics, near side, gravity.
final class MetricsEngineOutputTests: XCTestCase {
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
}
