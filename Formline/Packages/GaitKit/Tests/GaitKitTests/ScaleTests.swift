import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Spec §4.1 scale, in priority order.
final class ScaleTests: XCTestCase {
    private func context(heightCm: Double? = 180, legOverrideCm: Double? = nil, calibration: StandingCalibration? = nil,
                         runningLeg: Double? = 300) -> ScaleContext {
        ScaleContext(capture: Samples.captureMetadata(calibration: calibration),
                     profile: RunnerProfile(heightCm: heightCm, legLengthCmOverride: legOverrideCm),
                     runningLegLengthPixels: runningLeg)
    }

    private struct FixedSource: ReferenceObjectScaleSource, LidarScaleSource {
        var value: ScaleEstimate?
        func estimate(_ context: ScaleContext) -> ScaleEstimate? { value }
    }

    // MARK: Standing height (priority 2)

    /// "Pixel height = ankle→nose distance + a head offset of 0.06 × height": metres per pixel = height ÷
    /// (ankle→nose pixels ÷ 0.94).
    func testStandingHeightFormula() throws {
        // 1.80 m runner, ankle→nose 564 px ⇒ pixel height 600 px ⇒ 3 mm per pixel. Same leg pixels: no correction.
        let calibration = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: 300)
        let estimate = try XCTUnwrap(StandingHeightScaleSource().estimate(context(calibration: calibration, runningLeg: 300)))
        XCTAssertEqual(estimate.metersPerPixel, 1.80 / 600, accuracy: 1e-12)
        XCTAssertEqual(estimate.method, .standingHeight)
        XCTAssertEqual(estimate.relativeUncertainty, 0.03)
    }

    /// "Correct with the leg-length ratio": standing leg pixels ÷ running leg pixels.
    func testLegLengthRatioCorrectsForARunnerWhoPassesAtADifferentDistance() throws {
        let calibration = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: 300)
        // The runner passes further away: their leg measures 240 px instead of 300 px, so each pixel is worth more.
        let far = try XCTUnwrap(StandingHeightScaleSource().estimate(context(calibration: calibration, runningLeg: 240)))
        XCTAssertEqual(far.metersPerPixel, 1.80 / 600 * 300 / 240, accuracy: 1e-12)
        // Nearer: 360 px.
        let near = try XCTUnwrap(StandingHeightScaleSource().estimate(context(calibration: calibration, runningLeg: 360)))
        XCTAssertEqual(near.metersPerPixel, 1.80 / 600 * 300 / 360, accuracy: 1e-12)
    }

    func testWithoutLegPixelsTheStandingScaleIsUsedUncorrectedWithALargerUncertainty() throws {
        let noStandingLeg = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: nil)
        let first = try XCTUnwrap(StandingHeightScaleSource().estimate(context(calibration: noStandingLeg, runningLeg: 240)))
        XCTAssertEqual(first.metersPerPixel, 1.80 / 600, accuracy: 1e-12)
        XCTAssertEqual(first.relativeUncertainty, 0.06)
        let noRunningLeg = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: 300)
        let second = try XCTUnwrap(StandingHeightScaleSource().estimate(context(calibration: noRunningLeg, runningLeg: nil)))
        XCTAssertEqual(second.metersPerPixel, 1.80 / 600, accuracy: 1e-12)
        XCTAssertGreaterThan(second.relativeUncertainty, 0.03)
    }

    func testStandingHeightNeedsHeightAndACalibration() {
        let calibration = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: 300)
        XCTAssertNil(StandingHeightScaleSource().estimate(context(heightCm: nil, calibration: calibration)))
        XCTAssertNil(StandingHeightScaleSource().estimate(context(heightCm: 180, calibration: nil)))
        XCTAssertNil(StandingHeightScaleSource().estimate(context(calibration: StandingCalibration(ankleToNosePixels: 0, legLengthPixels: 300))))
        // A leg-length override is not a height: the standing method cannot use it.
        XCTAssertNil(StandingHeightScaleSource().estimate(context(heightCm: nil, legOverrideCm: 95, calibration: calibration)))
    }

    // MARK: Fallback (no calibration)

    func testFallbackUsesTheProfilesLegLengthLessTheAnkleHeight() throws {
        // 1.80 m ⇒ leg 0.954 m (0.53 × height), ankle 0.0702 m (0.039 × height) ⇒ hip→ankle 0.8838 m over 300 px.
        let estimate = try XCTUnwrap(LegLengthFallbackScaleSource().estimate(context(runningLeg: 300)))
        XCTAssertEqual(estimate.metersPerPixel, (0.53 - 0.039) * 1.80 / 300, accuracy: 1e-12)
        XCTAssertEqual(estimate.method, .legLengthFallback)
        XCTAssertEqual(estimate.relativeUncertainty, 0.10)
        XCTAssertGreaterThan(estimate.relativeUncertainty, GaitConfiguration().standingScaleRelativeUncertainty, "a larger relativeUncertainty")
    }

    func testFallbackHonoursALegLengthOverride() throws {
        // Override 1.00 m with a known height of 1.80 m.
        let withHeight = try XCTUnwrap(LegLengthFallbackScaleSource().estimate(context(legOverrideCm: 100, runningLeg: 300)))
        XCTAssertEqual(withHeight.metersPerPixel, (1.00 - 0.039 * 1.80) / 300, accuracy: 1e-12)
        // Override only: the ankle is taken as the same share of the leg (0.039 ÷ 0.53).
        let overrideOnly = try XCTUnwrap(LegLengthFallbackScaleSource().estimate(context(heightCm: nil, legOverrideCm: 100, runningLeg: 300)))
        XCTAssertEqual(overrideOnly.metersPerPixel, 1.00 * (1 - 0.039 / 0.53) / 300, accuracy: 1e-12)
    }

    /// "No height and no override → no scale (nil), never a guess."
    func testNoHeightAndNoOverrideMeansNoScale() throws {
        let calibration = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: 300)
        let nothing = context(heightCm: nil, calibration: calibration)
        XCTAssertNil(ScaleEstimator().estimate(nothing, flags: .defaults))
        XCTAssertNil(LegLengthFallbackScaleSource().estimate(context(runningLeg: nil)), "no leg in the clip: nothing to compare with")

        let run = try SyntheticClips.outdoor()
        let analysis = GaitAnalyzer().analyze(GaitInput(track: run.track, capture: run.capture, profile: RunnerProfile()))
        XCTAssertNil(analysis.scale)
        XCTAssertNil(analysis.speedMetersPerSecond, "no scale, so no overground speed either")
        XCTAssertNil(analysis.speedSource)
        XCTAssertFalse(analysis.steps.isEmpty, "events do not need a scale")
    }

    // MARK: Priority order and flags

    func testPriorityOrder() throws {
        let calibration = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: 300)
        let both = context(calibration: calibration)
        XCTAssertEqual(ScaleEstimator().estimate(both, flags: .defaults)?.method, .standingHeight, "calibration beats the fallback")
        XCTAssertEqual(ScaleEstimator().estimate(context(calibration: nil), flags: .defaults)?.method, .legLengthFallback)

        let reference = FixedSource(value: ScaleEstimate(metersPerPixel: 0.01, method: .referenceObject, relativeUncertainty: 0.01))
        let lidar = FixedSource(value: ScaleEstimate(metersPerPixel: 0.02, method: .lidar, relativeUncertainty: 0.02))
        let estimator = ScaleEstimator(referenceObject: reference, lidar: lidar)
        let all = FeatureFlags(overrides: [.referenceObjectScale: true, .lidarScale: true])
        // 1. reference object, 2. standing height, 3. LiDAR, 4. fallback.
        XCTAssertEqual(estimator.estimate(both, flags: all)?.method, .referenceObject)
        XCTAssertEqual(estimator.estimate(both, flags: FeatureFlags(overrides: [.lidarScale: true]))?.method, .standingHeight)
        XCTAssertEqual(estimator.estimate(context(calibration: nil), flags: all.setting(.referenceObjectScale, to: false))?.method, .lidar)
        XCTAssertEqual(estimator.sources(flags: all).count, 4)
    }

    /// Both flagged sources are off by default, even when an implementation is injected.
    func testFlaggedSourcesAreIgnoredWhileTheirFlagsAreOff() {
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.referenceObjectScale))
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.lidarScale))
        let injected = FixedSource(value: ScaleEstimate(metersPerPixel: 0.5, method: .referenceObject, relativeUncertainty: 0))
        let estimator = ScaleEstimator(referenceObject: injected, lidar: injected)
        XCTAssertEqual(estimator.estimate(context(calibration: nil), flags: .defaults)?.method, .legLengthFallback)
        XCTAssertEqual(estimator.sources(flags: .defaults).count, 2)
    }

    /// [v2] / flagged: with the flag on but no implementation (the shipping state) the slot yields nothing.
    func testFlagsOnWithoutAnImplementationFallThrough() {
        let flags = FeatureFlags(overrides: [.referenceObjectScale: true, .lidarScale: true])
        let calibration = StandingCalibration(ankleToNosePixels: 564, legLengthPixels: 300)
        XCTAssertEqual(ScaleEstimator().estimate(context(calibration: calibration), flags: flags)?.method, .standingHeight)
        XCTAssertNil(ScaleEstimator().estimate(context(heightCm: nil, calibration: calibration), flags: flags))
        // A flagged source that cannot say (nil) or says nonsense is skipped.
        let silent = ScaleEstimator(referenceObject: FixedSource(value: nil),
                                    lidar: FixedSource(value: ScaleEstimate(metersPerPixel: -1, method: .lidar, relativeUncertainty: 0)))
        XCTAssertEqual(silent.estimate(context(calibration: nil), flags: flags)?.method, .legLengthFallback)
    }

    // MARK: Against the synthetic runner

    /// Stated tolerance: 0.5 % on clean clips with a standing calibration, 1.5 % with detector noise or 10° of yaw.
    func testStandingScaleMatchesGroundTruthAcrossTheGrid() throws {
        for environment in SyntheticClips.environments {
            for preset in SyntheticClips.presets {
                let run = try SyntheticClips.run(SyntheticClips.config(preset.config, fps: 120, environment: environment, footKeypoints: false))
                let scale = try XCTUnwrap(SyntheticClips.analyze(run).scale, "\(preset.name) \(environment.rawValue)")
                XCTAssertEqual(scale.method, .standingHeight)
                let tolerance = (preset.isNoisy || preset.name == "yawed") ? 0.015 : 0.005
                XCTAssertEqual(scale.metersPerPixel, run.truth.metersPerPixel, accuracy: tolerance * run.truth.metersPerPixel,
                               "\(preset.name) \(environment.rawValue)")
            }
        }
    }

    /// The correction matters: calibrated at the treadmill distance, then filmed from twice as far.
    func testScaleFollowsTheRunnerToADifferentDistance() throws {
        let standing = try SyntheticClips.treadmill()
        let calibration = standing.standingCalibration
        let far = try SyntheticClips.treadmill { $0.pixelsPerMeter = standing.config.resolvedPixelsPerMeter / 2 }
        var capture = far.capture
        capture.calibration = calibration                         // measured where the runner stood, at the near distance
        let analysis = GaitAnalyzer().analyze(GaitInput(track: far.track, capture: capture, profile: far.profile))
        let scale = try XCTUnwrap(analysis.scale)
        XCTAssertEqual(scale.metersPerPixel, far.truth.metersPerPixel, accuracy: 0.005 * far.truth.metersPerPixel)
        XCTAssertEqual(far.truth.metersPerPixel, 2 * standing.truth.metersPerPixel, accuracy: 1e-12)
    }

    /// Fallback tolerance: 2 % on the synthetic runner (whose proportions are the anthropometric ones assumed).
    func testFallbackScaleWithoutCalibrationIsWithinTwoPercentAndCarriesItsUncertainty() throws {
        for environment in SyntheticClips.environments {
            let run = try SyntheticClips.run(SyntheticClips.config(.typical, fps: 120, environment: environment, footKeypoints: false))
            var capture = run.capture
            capture.calibration = nil
            let analysis = GaitAnalyzer().analyze(GaitInput(track: run.track, capture: capture, profile: run.profile))
            let scale = try XCTUnwrap(analysis.scale)
            XCTAssertEqual(scale.method, .legLengthFallback)
            XCTAssertEqual(scale.relativeUncertainty, 0.10)
            XCTAssertEqual(scale.metersPerPixel, run.truth.metersPerPixel, accuracy: 0.02 * run.truth.metersPerPixel)
        }
    }
}
