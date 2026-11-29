import Core
import XCTest
@testable import TestSupport

/// Configuration: defaults, coding, validation and the errors the runner throws instead of a broken pose.
final class SyntheticRunnerConfigTests: XCTestCase {
    func testDefaultsAreTheDocumentedOnes() {
        let config = SyntheticRunnerConfig()
        XCTAssertEqual(config.view, .side)
        XCTAssertEqual(config.environment, .treadmill)
        XCTAssertEqual(config.fps, 240)
        XCTAssertEqual(config.durationSeconds, 10)
        XCTAssertEqual(config.imageSize, PixelSize(width: 1920, height: 1080), "1920 × 1080 landscape")
        XCTAssertEqual(config.runnerHeightMeters, 1.75)
        XCTAssertNil(config.legLengthMetersOverride)
        XCTAssertEqual(config.legLengthMeters, 0.53 * 1.75, accuracy: 1e-12)
        XCTAssertEqual(config.speedMetersPerSecond, 3.3)
        XCTAssertEqual(config.passCount, 2)
        XCTAssertTrue(config.alternatingDirections)
        XCTAssertEqual(config.cameraYawDegrees, 0)
        XCTAssertEqual(config.keypointNoisePixels, 0)
        XCTAssertEqual(config.frameDropoutProbability, 0)
        XCTAssertTrue(config.includeFootKeypoints)
        XCTAssertEqual(config.frameCount, 2400)
        XCTAssertEqual(SyntheticRunnerConfig.typical, config)
        XCTAssertEqual(SyntheticRunner().config, config)
    }

    func testConfigurationRoundTripsThroughJSONAndMissingKeysKeepTheirDefaults() throws {
        var config = SyntheticRunnerConfig.overstrider
        config.environment = .outdoor
        config.legLengthMetersOverride = 0.95
        config.pixelsPerMeter = 210
        config.seed = UInt64.max - 3
        config.treadmillNearSide = .left
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(SyntheticRunnerConfig.self, from: data), config)

        XCTAssertEqual(try JSONDecoder().decode(SyntheticRunnerConfig.self, from: Data("{}".utf8)), SyntheticRunnerConfig())
        let partial = try JSONDecoder().decode(SyntheticRunnerConfig.self, from: Data(#"{"fps": 60, "environment": "outdoor", "cadenceSPM": 182}"#.utf8))
        var expected = SyntheticRunnerConfig()
        expected.fps = 60
        expected.environment = .outdoor
        expected.cadenceSPM = 182
        XCTAssertEqual(partial, expected)
        XCTAssertThrowsError(try JSONDecoder().decode(SyntheticRunnerConfig.self, from: Data(#"{"fps": "fast"}"#.utf8)), "a wrong type is still an error")
    }

    func testTypicalForASpeedFollowsTheMiddleOfTheSpeedAwareBands() {
        XCTAssertEqual(SyntheticRunnerConfig.typical(speed: 3.3).cadenceSPM, 170, accuracy: 1e-9)
        XCTAssertEqual(SyntheticRunnerConfig.typical(speed: 3.3).contactTimeMs, 250, accuracy: 1e-9)
        XCTAssertEqual(SyntheticRunnerConfig.typical(speed: 3.3), SyntheticRunnerConfig(), "3.3 m/s is the default runner")
        XCTAssertEqual(SyntheticRunnerConfig.slow.speedMetersPerSecond, 2.5)
        XCTAssertEqual(SyntheticRunnerConfig.fast.speedMetersPerSecond, 5.0)
        XCTAssertGreaterThan(SyntheticRunnerConfig.fast.cadenceSPM, SyntheticRunnerConfig.slow.cadenceSPM)
        XCTAssertLessThan(SyntheticRunnerConfig.fast.contactTimeMs, SyntheticRunnerConfig.slow.contactTimeMs)
        // Clamped at the ends of the table, like the bands themselves.
        XCTAssertEqual(SyntheticRunnerConfig.typical(speed: 2.0).cadenceSPM, SyntheticRunnerConfig.slow.cadenceSPM)
        // Above the table the contact LENGTH is held, so the contact time keeps shrinking.
        XCTAssertEqual(SyntheticRunnerConfig.typical(speed: 6.0).contactTimeMs * 6.0, SyntheticRunnerConfig.fast.contactTimeMs * 5.0, accuracy: 1e-9)
        XCTAssertGreaterThan(SyntheticRunnerConfig.typical(speed: 6.0).cadenceSPM, SyntheticRunnerConfig.fast.cadenceSPM)
        XCTAssertEqual(SyntheticRunnerConfig.treadmill(beltSpeed: 4.0).environment, .treadmill)
        XCTAssertEqual(SyntheticRunnerConfig.outdoorOutAndBack.environment, .outdoor)
        XCTAssertEqual(SyntheticRunnerConfig.yawed(degrees: -9).cameraYawDegrees, -9)
        XCTAssertGreaterThan(SyntheticRunnerConfig.noisy.keypointNoisePixels, 1)
        XCTAssertGreaterThan(SyntheticRunnerConfig.noisy.jointDropoutProbability, 0)
        XCTAssertGreaterThan(SyntheticRunnerConfig.noisy.frameDropoutProbability, 0)
    }

    /// "Throw `SyntheticRunnerError.viewNotImplemented` for .rear."
    func testRearViewIsNotImplementedYet() {
        var config = SyntheticRunnerConfig()
        config.view = .rear
        XCTAssertThrowsError(try SyntheticRunner(config: config).generate()) {
            XCTAssertEqual($0 as? SyntheticRunnerError, .viewNotImplemented)
        }
    }

    func testMeaninglessValuesAreRejectedBeforeAnyKinematics() {
        let mutations: [(String, (inout SyntheticRunnerConfig) -> Void)] = [
            ("fps", { $0.fps = 0 }), ("duration", { $0.durationSeconds = -1 }), ("image", { $0.imageSize = PixelSize(width: 0, height: 100) }),
            ("height", { $0.runnerHeightMeters = 0.2 }), ("speed", { $0.speedMetersPerSecond = 0 }), ("cadence", { $0.cadenceSPM = 20 }),
            ("contact", { $0.contactTimeMs = 5 }), ("oscillation", { $0.verticalOscillationCm = 0 }), ("probability", { $0.jointDropoutProbability = 1.5 }),
            ("confidence", { $0.nearConfidence = -0.1 }), ("noise", { $0.keypointNoisePixels = -1 }), ("passes", { $0.passCount = 0 }),
            ("yaw", { $0.cameraYawDegrees = 90 }), ("nan", { $0.trunkLeanDegrees = .nan }), ("scale", { $0.pixelsPerMeter = 0 }),
            ("leg", { $0.legLengthMetersOverride = 2 }), ("infinite", { $0.gapSeconds = .infinity }),
        ]
        for (name, mutate) in mutations {
            var config = SyntheticRunnerConfig()
            mutate(&config)
            XCTAssertThrowsError(try SyntheticRunner(config: config).generate(), name) { error in
                guard case SyntheticRunnerError.invalidConfiguration = error else { return XCTFail("\(name): \(error)") }
            }
        }
    }

    /// "If a config is infeasible, throw `SyntheticRunnerError.infeasibleKinematics(reason)` — never emit a broken pose."
    func testInfeasibleGaitsThrowWithAReason() {
        let mutations: [(String, (inout SyntheticRunnerConfig) -> Void)] = [
            ("foot lands further than the leg reaches", { $0.footLandingFractionOfLegLength = 0.95 }),
            ("contact longer than the leg can span", { $0.speedMetersPerSecond = 6; $0.contactTimeMs = 300; $0.cadenceSPM = 150 }),
            ("no flight phase", { $0.contactTimeMs = 400; $0.cadenceSPM = 180 }),
        ]
        for (name, mutate) in mutations {
            var config = SyntheticRunnerConfig()
            mutate(&config)
            XCTAssertThrowsError(try SyntheticRunner(config: config).generate(), name) { error in
                guard case SyntheticRunnerError.infeasibleKinematics(let reason) = error else { return XCTFail("\(name): \(error)") }
                XCTAssertFalse(reason.isEmpty)
                XCTAssertTrue("\(error)".contains("infeasible kinematics"), "the description names the problem")
            }
        }
    }

    /// Whatever the configuration, the runner either throws or returns poses that pass the kinematic checks.
    func testAGridOfConfigurationsEitherThrowsOrProducesAValidGait() throws {
        var generated = 0
        var refused = 0
        for speed in [2.2, 3.0, 3.8, 4.6, 5.4] {
            for strike in [-10.0, 0, 5, 18] {
                for landing in [0.08, 0.16, 0.26] {
                    for knee in [5.0, 14, 24] {
                        var config = SyntheticRunnerConfig.typical(speed: speed)
                        config.footStrikeAngleDegrees = strike
                        config.footLandingFractionOfLegLength = landing
                        config.kneeFlexionAtICDegrees = knee
                        do {
                            let model = try SagittalRunnerModel(parameters: config.modelParameters)
                            generated += 1
                            let start = model.timing.initialContact(.left, index: 0)
                            for step in 0..<300 {
                                let leg = model.leg(.left, at: start + model.timing.strideTime * Double(step) / 300)
                                let reach = (leg.ankle - leg.hip).length
                                XCTAssertLessThanOrEqual(reach, model.dimensions.leg.maxReach + 1e-9)
                                XCTAssertEqual((leg.knee - leg.hip).length, model.dimensions.thigh, accuracy: 1e-9)
                                XCTAssertEqual((leg.ankle - leg.knee).length, model.dimensions.shank, accuracy: 1e-9)
                                XCTAssertGreaterThanOrEqual(min(leg.foot.heelContact.y, leg.foot.bigToe.y), -0.0005 - 1e-9)
                            }
                        } catch SyntheticRunnerError.infeasibleKinematics {
                            refused += 1
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(generated, 60, "most ordinary combinations are performable (\(generated) generated, \(refused) refused)")
        XCTAssertGreaterThan(refused, 0, "…and impossible ones are refused, not faked")
    }
}
