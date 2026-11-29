import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// What the engine refuses to report, and what it reports with a caveat: [F] fallbacks, view gating,
/// frame-rate rules for S8 and S9, and inputs with nothing in them.
final class MetricsEngineGatingTests: XCTestCase {
    private var catalog: BandsCatalog!

    override func setUpWithError() throws {
        catalog = try Fixtures.catalog()
    }

    private func typical(fps: Double = 240, seconds: Double = 6, foot: Bool = true) -> SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig.typical.clip(fps: fps, seconds: seconds)
        config.includeFootKeypoints = foot
        return config
    }

    // MARK: - [F] fallbacks

    /// §4.1: "If FootPose is unavailable … [F] metrics fall back to ankle-only computation, capped at low
    /// confidence (S2, S8). S9 becomes notReported."
    func testFootModelFallback() throws {
        let scenario = try Scenario(typical(foot: false), catalog: catalog)
        XCTAssertFalse(scenario.gait.usedFootKeypoints)
        for metric in [MetricID.footLandingDistance, .groundContactTime, .dutyFactor] {
            let value = try XCTUnwrap(scenario.value(metric))
            XCTAssertNotNil(value.value, "\(metric.rawValue) is still computed, from the ankle")
            XCTAssertTrue(value.annotations.contains(.ankleFallback), metric.rawValue)
            XCTAssertTrue(value.confidence.reasons.contains(.noFootModel), metric.rawValue)
            XCTAssertEqual(value.confidence.tier, .low, metric.rawValue)
            XCTAssertEqual(value.status, .notMeasured, "\(metric.rawValue): no status chip at low confidence")
        }
        // The ankle is ahead of the heel, so the ankle-based landing distance reads longer than the heel-based truth.
        let landingError = try XCTUnwrap(scenario.error(.footLandingDistance))
        XCTAssertGreaterThan(landingError, 3)
        XCTAssertLessThan(landingError, 9)
        let strike = try XCTUnwrap(scenario.value(.footStrikeAngle))
        XCTAssertNil(strike.value)
        XCTAssertEqual(strike.confidence.tier, .notReported)
        XCTAssertEqual(strike.confidence.reasons, [.noFootModel])
        XCTAssertTrue(strike.annotations.isEmpty, "no pattern is named for a value that is not reported")
        // Assumption: ankle-derived events blur "at IC", so S3 and S4 are capped at medium.
        for metric in [MetricID.shankAngleAtIC, .kneeFlexionAtIC] {
            XCTAssertEqual(scenario.tier(metric), .medium, metric.rawValue)
            XCTAssertEqual(scenario.reasons(metric), [.noFootModel], metric.rawValue)
            XCTAssertFalse(scenario.value(metric)?.annotations.contains(.ankleFallback) ?? true, "\(metric.rawValue) never used the heel")
        }
        // Everything else is unaffected.
        for metric in [MetricID.cadence, .peakStanceKneeFlexion, .trunkLean, .verticalOscillation, .speed] {
            XCTAssertFalse(scenario.reasons(metric).contains(.noFootModel), metric.rawValue)
        }
        XCTAssertEqual(scenario.tier(.cadence), .high)
    }

    /// With FootPose the same clip measures from the heel, with no caveat.
    func testWithFootModelNoFallback() throws {
        let scenario = try Scenario(typical(), catalog: catalog)
        for metric in [MetricID.footLandingDistance, .groundContactTime, .dutyFactor] {
            XCTAssertFalse(scenario.value(metric)?.annotations.contains(.ankleFallback) ?? true, metric.rawValue)
            XCTAssertFalse(scenario.reasons(metric).contains(.noFootModel), metric.rawValue)
        }
        XCTAssertEqual(scenario.tier(.footLandingDistance), .medium)
        XCTAssertEqual(scenario.tier(.groundContactTime), .high)
        XCTAssertEqual(scenario.tier(.footStrikeAngle), .medium)
    }

    /// "no model file, or flag `footPose` off": the flag alone forces the fallback, even with keypoints in the track.
    func testFootPoseFlagOffForcesTheFallback() throws {
        let scenario = try Scenario(typical(), catalog: catalog, flags: FeatureFlags(overrides: [.footPose: false]))
        XCTAssertTrue(scenario.run.track.hasFootKeypoints)
        XCTAssertEqual(scenario.tier(.footLandingDistance), .low)
        XCTAssertTrue(scenario.value(.footLandingDistance)?.annotations.contains(.ankleFallback) ?? false)
        XCTAssertGreaterThan(try XCTUnwrap(scenario.error(.footLandingDistance)), 3, "measured from the ankle, not the heel")
        XCTAssertEqual(scenario.tier(.groundContactTime), .low)
        XCTAssertEqual(scenario.tier(.footStrikeAngle), .notReported)
        XCTAssertEqual(scenario.reasons(.footStrikeAngle), [.noFootModel])
    }

    // MARK: - View gating

    /// "Never compute frontal-plane metrics from a side clip (or sagittal ones from a rear clip)."
    func testRearClipNeverYieldsSideMetrics() throws {
        let scenario = try Scenario(typical(seconds: 3), catalog: catalog) { input in
            input.capture.view = .rear
            input.capture.fingerprint.view = .rear
        }
        XCTAssertEqual(Set(scenario.values.keys), Set(MetricID.mvpSideMetrics))
        for metric in MetricID.mvpSideMetrics {
            let value = try XCTUnwrap(scenario.value(metric))
            XCTAssertNil(value.value, metric.rawValue)
            XCTAssertEqual(value.confidence.tier, .notReported, metric.rawValue)
            XCTAssertEqual(value.confidence.reasons, [.viewCannotSeeMetric], metric.rawValue)
            XCTAssertEqual(value.status, .notMeasured)
        }
    }

    /// A side clip never yields R metrics — the calculator is not even run.
    func testSideClipNeverYieldsRearMetrics() throws {
        let input = try Scenario(typical(seconds: 3), catalog: catalog).input
        let rear = SpyCalculator(metrics: [.pelvicDropLeft, .pelvicDropRight, .stepWidth], value: 4)
        let side = SpyCalculator(metrics: [.kneeFlexionAtIC], value: 15)
        let engine = MetricsEngine(bands: catalog, calculators: [rear, side])

        // Flag off (the default): the rear metrics are not listed at all.
        let hidden = engine.compute(input)
        XCTAssertEqual(hidden.map(\.metric), [.kneeFlexionAtIC])
        XCTAssertEqual(rear.calls, 0)
        XCTAssertEqual(side.calls, 1)

        // Flag on, side clip: listed, not reported, and never computed.
        var flagged = input
        flagged.flags = FeatureFlags(overrides: [.rearView: true])
        let gated = engine.compute(flagged)
        XCTAssertEqual(gated.map(\.metric), [.kneeFlexionAtIC, .pelvicDropLeft, .pelvicDropRight, .stepWidth])
        for value in gated where value.metric.view == .rear {
            XCTAssertNil(value.value, value.metric.rawValue)
            XCTAssertEqual(value.confidence.reasons, [.viewCannotSeeMetric], value.metric.rawValue)
        }
        XCTAssertEqual(rear.calls, 0, "a rear-view calculator must never run on a side clip")

        // Flag on, rear clip: now the rear calculator runs and the side one does not.
        var rearClip = flagged
        rearClip.capture.view = .rear
        let fromBehind = engine.compute(rearClip)
        XCTAssertEqual(rear.calls, 1)
        XCTAssertEqual(side.calls, 2, "only the two side-clip runs")
        XCTAssertEqual(fromBehind.first { $0.metric == .kneeFlexionAtIC }?.confidence.reasons, [.viewCannotSeeMetric])
        XCTAssertNotNil(fromBehind.first { $0.metric == .pelvicDropLeft }?.value)
    }

    // MARK: - S8 frame-rate rules

    /// "S8 only at ≥ 120 fps; at 60 fps it is reported as an estimate (±17 ms), capped at low."
    func testContactTimeAtSixtyFramesIsAnEstimate() throws {
        let scenario = try Scenario(typical(fps: 60), catalog: catalog)
        let contact = try XCTUnwrap(scenario.value(.groundContactTime))
        XCTAssertNotNil(contact.value)
        XCTAssertTrue(contact.annotations.contains(.estimatePlusMinus(17)))
        XCTAssertTrue(contact.confidence.reasons.contains(.contactTimeEstimate))
        XCTAssertEqual(contact.confidence.tier, .low)
        XCTAssertEqual(contact.status, .notMeasured)
        XCTAssertNil(contact.interval95, "the ± of the estimate replaces the bootstrap interval")
        let duty = try XCTUnwrap(scenario.value(.dutyFactor))
        XCTAssertEqual(duty.confidence.tier, .low)
        XCTAssertTrue(duty.confidence.reasons.contains(.contactTimeEstimate))
        XCTAssertFalse(duty.annotations.contains(.estimatePlusMinus(17)), "±17 ms is not a duty-factor quantity")
        // Cadence does not have this problem: "high at ≥ 60 fps".
        XCTAssertEqual(scenario.tier(.cadence), .high)
    }

    func testContactTimeTiersByFrameRate() throws {
        let at240 = try Scenario(typical(fps: 240), catalog: catalog)
        XCTAssertEqual(at240.tier(.groundContactTime), .high)
        XCTAssertEqual(at240.value(.groundContactTime)?.annotations, [])
        XCTAssertNotNil(at240.value(.groundContactTime)?.interval95)
        let at120 = try Scenario(typical(fps: 120), catalog: catalog)
        XCTAssertEqual(at120.tier(.groundContactTime), .medium)
        XCTAssertEqual(at120.reasons(.groundContactTime), [.lowFps])
        XCTAssertEqual(at120.value(.groundContactTime)?.status, .typical)
        // Below 60 fps: not reported.
        let at30 = try Scenario(typical(fps: 30), catalog: catalog)
        for metric in [MetricID.groundContactTime, .dutyFactor] {
            XCTAssertNil(at30.number(metric), metric.rawValue)
            XCTAssertEqual(at30.tier(metric), .notReported)
            XCTAssertTrue(at30.reasons(metric).contains(.lowFps), metric.rawValue)
        }
        XCTAssertEqual(at30.tier(.cadence), .medium, "S1 is high only at ≥ 60 fps")
    }

    // MARK: - S9 rules

    /// "S9 needs foot keypoints AND ≥ 120 fps, else notReported."
    func testFootStrikeNeedsFootKeypointsAndFrameRate() throws {
        for fps in [120.0, 240] {
            let scenario = try Scenario(typical(fps: fps), catalog: catalog)
            XCTAssertNotNil(scenario.number(.footStrikeAngle), "\(fps)")
            XCTAssertEqual(scenario.tier(.footStrikeAngle), .medium, "medium at ≥ 120 fps")
        }
        for fps in [60.0, 30] {
            let scenario = try Scenario(typical(fps: fps), catalog: catalog)
            XCTAssertNil(scenario.number(.footStrikeAngle), "\(fps)")
            XCTAssertEqual(scenario.tier(.footStrikeAngle), .notReported)
            XCTAssertTrue(scenario.reasons(.footStrikeAngle).contains(.lowFps))
        }
        let noFoot = try Scenario(typical(fps: 240, foot: false), catalog: catalog)
        XCTAssertEqual(noFoot.tier(.footStrikeAngle), .notReported)
    }

    /// "pattern RFS > 8°, MFS −1.6…8°, FFS < −1.6°; status is always typical."
    func testFootStrikePatternIsDescriptiveAndAlwaysTypical() throws {
        var midfoot = SyntheticRunnerConfig.typical.clip(fps: 240)
        midfoot.footStrikeAngleDegrees = 3
        let cases: [(SyntheticRunnerConfig, FootStrikePattern)] = [
            (SyntheticRunnerConfig.typical.clip(fps: 240), .rearfoot),
            (SyntheticRunnerConfig.overstrider.clip(fps: 240), .rearfoot),
            (midfoot, .midfoot),
            (SyntheticRunnerConfig.forefoot.clip(fps: 240), .forefoot),
        ]
        for (config, pattern) in cases {
            let scenario = try Scenario(config, catalog: catalog)
            XCTAssertEqual(scenario.run.truth.footStrikePattern, pattern)
            let strike = try XCTUnwrap(scenario.value(.footStrikeAngle))
            XCTAssertTrue(strike.annotations.contains(.footStrike(pattern)), "\(strike.annotations)")
            XCTAssertEqual(strike.status, .typical, "no pattern is correct: the status is always typical")
            XCTAssertEqual(strike.distanceOutside, 0)
            XCTAssertNil(strike.band, "there is no band to be outside of")
        }
    }

    /// "subtract the standing foot angle from calibration."
    func testFootStrikeSubtractsTheStandingAngle() throws {
        var config = SyntheticRunnerConfig.typical.clip(fps: 240)
        config.heelKeypointLiftMeters = 0.03
        let scenario = try Scenario(config, catalog: catalog)
        let standing = try XCTUnwrap(scenario.run.capture.calibration?.standingFootAngleRightDegrees)
        XCTAssertGreaterThan(abs(standing), 3, "a lifted heel keypoint gives a standing angle worth subtracting")
        XCTAssertLessThan(abs(try XCTUnwrap(scenario.error(.footStrikeAngle))), 1.5)
        XCTAssertEqual(scenario.tier(.footStrikeAngle), .medium)

        // Without the calibration nothing can be subtracted: the value is off by the standing angle, and says so.
        let uncalibrated = try Scenario(config, catalog: catalog) { $0.capture.calibration = nil }
        let raw = try XCTUnwrap(uncalibrated.value(.footStrikeAngle))
        XCTAssertEqual(try XCTUnwrap(raw.value) - (try XCTUnwrap(scenario.number(.footStrikeAngle))), standing, accuracy: 0.01)
        XCTAssertEqual(raw.confidence.tier, .low)
        XCTAssertTrue(raw.confidence.reasons.contains(.noStandingCalibration))
        XCTAssertEqual(raw.status, .notMeasured)
        XCTAssertFalse(raw.annotations.contains { if case .footStrike = $0 { true } else { false } }, "no pattern is named at low confidence")
    }

    // MARK: - Nothing to measure

    func testEmptyGaitAnalysisReportsNothingButAnEnteredSpeed() throws {
        var input = try Scenario(typical(seconds: 2), catalog: catalog).input
        input.gait = GaitAnalysis(events: [], steps: [])
        let values = MetricsEngine(bands: catalog).compute(input)
        XCTAssertEqual(values.map(\.metric), MetricID.mvpSideMetrics)
        for value in values where value.metric != .speed {
            XCTAssertNil(value.value, value.metric.rawValue)
            XCTAssertEqual(value.confidence.tier, .notReported, value.metric.rawValue)
            XCTAssertFalse(value.confidence.reasons.isEmpty, value.metric.rawValue)
        }
        XCTAssertEqual(values.first { $0.metric == .speed }?.value, 3.3, "the belt speed was entered; it needs no steps")
    }

    func testEmptyTracksDoNotCrash() throws {
        var input = try Scenario(typical(seconds: 2), catalog: catalog).input
        let empty = PoseTrack(frames: [], nominalFPS: 240, imageSize: PixelSize(width: 1920, height: 1080), hasFootKeypoints: false, source: .synthetic)
        input.rawTrack = empty
        input.smoothedTrack = empty
        let values = MetricsEngine(bands: catalog).compute(input)
        // Timing comes from the events alone; everything read from keypoints is gone.
        XCTAssertNotNil(values.first { $0.metric == .cadence }?.value)
        for metric in [MetricID.footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion, .trunkLean,
                       .verticalOscillation, .footStrikeAngle] {
            XCTAssertNil(values.first { $0.metric == metric }?.value, metric.rawValue)
        }
    }

    /// Frames rejected by the bone-length check are never used for angles.
    func testRejectedFramesAreNotUsed() throws {
        let reference = try Scenario(typical(seconds: 4), catalog: catalog)
        var input = reference.input
        input.gait.rejectedFrameIndices = Array(input.smoothedTrack.frames.indices)
        let values = MetricsEngine(bands: catalog).compute(input)
        XCTAssertNil(values.first { $0.metric == .kneeFlexionAtIC }?.value)
        XCTAssertNil(values.first { $0.metric == .trunkLean }?.value)
        XCTAssertNotNil(values.first { $0.metric == .cadence }?.value, "events are GaitKit's; cadence does not read frames")
        // A single rejected frame at a contact is bridged from its neighbours and changes almost nothing.
        var single = reference.input
        let contact = try XCTUnwrap(reference.gait.validNearSideSteps.first?.initialContact.frameIndex)
        single.gait.rejectedFrameIndices = [contact]
        let bridged = MetricsEngine(bands: catalog).compute(single)
        let knee = try XCTUnwrap(bridged.first { $0.metric == .kneeFlexionAtIC }?.value)
        XCTAssertEqual(knee, try XCTUnwrap(reference.number(.kneeFlexionAtIC)), accuracy: 0.3)
    }

    /// A step whose joints are below the critical-frame confidence floor (0.3) is not used for that metric.
    func testStepsBelowTheCriticalConfidenceFloorAreSkipped() throws {
        let reference = try Scenario(typical(seconds: 4), catalog: catalog)
        var input = reference.input
        let steps = reference.gait.validNearSideSteps
        let dropped = try XCTUnwrap(steps.first)
        input.rawTrack.frames[dropped.initialContact.frameIndex].joints[.knee(dropped.side)]?.confidence = 0.1
        let values = MetricsEngine(bands: catalog).compute(input)
        XCTAssertEqual(values.first { $0.metric == .kneeFlexionAtIC }?.validStepCount, steps.count - 1)
        XCTAssertEqual(values.first { $0.metric == .shankAngleAtIC }?.validStepCount, steps.count - 1)
        XCTAssertEqual(values.first { $0.metric == .trunkLean }?.validStepCount, reference.value(.trunkLean)?.validStepCount,
                       "the trunk lean does not use the knee")
    }
}

/// A calculator that counts how often it is asked to measure. The counter is protected by `lock`.
final class SpyCalculator: MetricCalculator, @unchecked Sendable {
    let metrics: [MetricID]
    private let value: Double
    private let lock = NSLock()
    private var count = 0

    init(metrics: [MetricID], value: Double) {
        self.metrics = metrics
        self.value = value
    }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        lock.lock()
        count += 1
        lock.unlock()
        return metrics.map { metric in
            var measurement = RawMeasurement(metric: metric)
            measurement.samples = [Double](repeating: value, count: 8)
            measurement.validStepCount = 8
            measurement.keypointConfidence = 0.9
            measurement.hipConfidence = 0.9
            return measurement
        }
    }
}
