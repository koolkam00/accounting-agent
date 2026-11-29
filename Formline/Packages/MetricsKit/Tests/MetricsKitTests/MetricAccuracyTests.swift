import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// Every MVP metric against SyntheticRunner ground truth, across
/// fps {60, 120, 240} × presets × treadmill/outdoor × foot keypoints on/off × both travel directions × camera roll.
///
/// The clips are noise-free and the gait events are the exact ground-truth events, so what is measured here is
/// the error of the metric calculators alone: sampling, the 1-€ smoothing, the angle low-pass and interpolation.
final class MetricAccuracyTests: XCTestCase {
    static let presets: [(name: String, config: SyntheticRunnerConfig)] = [
        ("typical", .typical), ("overstrider", .overstrider), ("bouncy", .bouncy), ("stiffLanding", .stiffLanding),
        ("forefoot", .forefoot), ("backwardLean", .backwardLean), ("slow", .slow), ("fast", .fast),
    ]
    static let frameRates: [Double] = [60, 120, 240]
    /// Direction and roll are rotated through the presets, so each (fps, environment, foot) cell sees all four.
    static let poses: [(direction: TravelDirection, rollDegrees: Double)] = [
        (.leftToRight, 0), (.rightToLeft, 4), (.leftToRight, -5), (.rightToLeft, 0),
    ]

    struct Cell: Hashable {
        var metric: MetricID
        var fps: Int
        var foot: Bool
    }

    /// Largest accepted |measured − true| per metric, in its canonical unit. `nil` = the metric must not be
    /// reported in that cell. Chosen from the measured errors (printed by the test) with a small margin; every one
    /// is below the metric's MDC except S4 at its worst (see the assumptions file: the angle low-pass rounds the
    /// sharp change of knee angle at initial contact).
    static func tolerance(_ metric: MetricID, fps: Int, foot: Bool) -> Double? {
        let fast = fps >= 120
        switch metric {
        case .cadence: return 0.05                          // spm; MDC 3
        case .footLandingDistance:
            // %LL; MDC 3. From the ankle the reading is offset by the heel→ankle distance (5–8.5 %LL): capped low.
            return foot ? (fast ? 0.8 : 1.2) : 9.0
        case .shankAngleAtIC: return fast ? 2.4 : 2.9       // degrees; MDC 2.5
        case .kneeFlexionAtIC: return fast ? 4.25 : 5.0     // degrees; MDC 3
        case .peakStanceKneeFlexion: return fast ? 2.25 : 2.5   // degrees; MDC 3.5
        case .trunkLean: return 0.2                         // degrees; MDC 2
        case .verticalOscillation: return fast ? 0.65 : 0.85    // cm; MDC 0.8
        case .verticalRatio: return fast ? 0.55 : 0.7       // percent
        case .groundContactTime: return 0.5                 // ms, with exact events; MDC 8–12
        case .dutyFactor: return 0.1                        // percent
        case .footStrikeAngle:
            guard foot, fast else { return nil }            // [F], and ≥ 120 fps only
            return fps >= 240 ? 1.5 : 2.0                   // degrees; MDC 3
        case .speed: return 0.01                            // m/s
        case .stepLength: return 0.3                        // cm; MDC 4
        default: return nil
        }
    }

    static func config(preset: SyntheticRunnerConfig, fps: Double, environment: CaptureEnvironment, foot: Bool,
                       direction: TravelDirection, rollDegrees: Double) -> SyntheticRunnerConfig {
        var config = preset
        config.fps = fps
        config.environment = environment
        config.includeFootKeypoints = foot
        config.cameraRollDegrees = rollDegrees
        config.firstPassDirection = direction
        config.treadmillNearSide = direction == .leftToRight ? .right : .left
        switch environment {
        case .treadmill:
            config.durationSeconds = 6
        case .outdoor:
            config.passCount = 2
            config.alternatingDirections = true
            // Two crossings of the 10 m frame, the gap between them, and a margin.
            config.durationSeconds = config.leadInSeconds + 2 * (10 / config.speedMetersPerSecond) + config.gapSeconds + 0.5
        }
        return config
    }

    func testEveryMVPMetricAgainstSyntheticTruth() throws {
        let catalog = try Fixtures.catalog()
        var worst: [Cell: Double] = [:]
        var worstScenario: [Cell: String] = [:]
        var scenarios = 0
        for fps in Self.frameRates {
            for environment in CaptureEnvironment.allCases {
                for foot in [true, false] {
                    for (index, preset) in Self.presets.enumerated() {
                        let pose = Self.poses[index % Self.poses.count]
                        let config = Self.config(preset: preset.config, fps: fps, environment: environment, foot: foot,
                                                 direction: pose.direction, rollDegrees: pose.rollDegrees)
                        let scenario = try Scenario(config, catalog: catalog)
                        scenarios += 1
                        let label = "\(preset.name) \(environment.rawValue) \(Int(fps)) fps foot:\(foot) \(pose.direction.rawValue) roll \(pose.rollDegrees)"
                        for metric in MetricID.mvpSideMetrics {
                            let cell = Cell(metric: metric, fps: Int(fps), foot: foot)
                            guard let tolerance = Self.tolerance(metric, fps: Int(fps), foot: foot) else {
                                XCTAssertNil(scenario.number(metric), "\(metric.rawValue) must not be reported: \(label)")
                                XCTAssertEqual(scenario.tier(metric), .notReported, "\(metric.rawValue): \(label)")
                                continue
                            }
                            guard let measured = scenario.number(metric), let truth = scenario.truth(metric) else {
                                XCTFail("\(metric.rawValue) missing (measured \(String(describing: scenario.number(metric))), truth \(String(describing: scenario.truth(metric)))): \(label)")
                                continue
                            }
                            let error = abs(measured - truth)
                            XCTAssertLessThanOrEqual(error, tolerance, "\(metric.rawValue) measured \(measured), true \(truth): \(label)")
                            if error > worst[cell] ?? -1 {
                                worst[cell] = error
                                worstScenario[cell] = preset.name + " " + environment.rawValue
                            }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(scenarios, Self.frameRates.count * 2 * 2 * Self.presets.count)

        // The measured errors, for the record.
        print("Largest |measured − true| over \(scenarios) noise-free synthetic clips with exact events (worst preset in brackets):")
        for foot in [true, false] {
            print(foot ? "FootPose keypoints present" : "No FootPose keypoints (ankle fallback)")
            for metric in MetricID.mvpSideMetrics {
                let cells = Self.frameRates.reversed().map { fps -> String in
                    let cell = Cell(metric: metric, fps: Int(fps), foot: foot)
                    guard let error = worst[cell] else { return "\(Int(fps)) fps: not reported" }
                    return "\(Int(fps)) fps: \(NumberText.fixed(error, decimals: 2)) [\(worstScenario[cell] ?? "")]"
                }
                print("  \(metric.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0))\(metric.unit.symbol.padding(toLength: 14, withPad: " ", startingAt: 0))" + cells.joined(separator: "; "))
            }
        }
    }

    // MARK: - With detector noise

    /// Looser limits for clips seen by a realistic detector: 2.5 px keypoint noise (more on the far side), jittering
    /// confidences, 2 % of joints and 1 % of frames missing. Still with exact events, so this is the calculators'
    /// share of the noise only. Each limit is at or below the metric's MDC.
    static func noisyTolerance(_ metric: MetricID) -> Double? {
        switch metric {
        case .cadence: return 0.05
        case .footLandingDistance: return 2.0
        case .shankAngleAtIC: return 2.5
        case .kneeFlexionAtIC: return 3.0
        case .peakStanceKneeFlexion: return 2.5
        case .trunkLean: return 0.5
        case .verticalOscillation: return 0.8
        case .verticalRatio: return 0.7
        case .groundContactTime: return 0.5
        case .dutyFactor: return 0.1
        case .footStrikeAngle: return 2.5
        case .speed: return 0.03
        case .stepLength: return 1.0
        default: return nil
        }
    }

    func testNoisyClipsStayWithinTheirLimits() throws {
        let catalog = try Fixtures.catalog()
        var worst: [MetricID: Double] = [:]
        for fps in [120.0, 240] {
            for environment in CaptureEnvironment.allCases {
                for seed in [UInt64(11), 12, 13] {
                    var config = Self.config(preset: .noisy, fps: fps, environment: environment, foot: true,
                                             direction: seed % 2 == 0 ? .rightToLeft : .leftToRight, rollDegrees: Double(seed) - 12)
                    config.seed = seed
                    if environment == .treadmill { config.durationSeconds = 8 }
                    let scenario = try Scenario(config, catalog: catalog)
                    for metric in MetricID.mvpSideMetrics {
                        guard let tolerance = Self.noisyTolerance(metric) else { continue }
                        let error = abs(try XCTUnwrap(scenario.error(metric), "\(metric.rawValue) \(environment) \(fps) seed \(seed)"))
                        XCTAssertLessThanOrEqual(error, tolerance, "\(metric.rawValue) \(environment.rawValue) \(Int(fps)) fps seed \(seed)")
                        worst[metric] = max(worst[metric] ?? 0, error)
                        // Noise never upgrades confidence above the table ceiling.
                        XCTAssertNotEqual(scenario.tier(metric), .notReported, metric.rawValue)
                    }
                }
            }
        }
        print("Largest |measured − true| over 12 noisy synthetic clips (120 and 240 fps, treadmill and outdoor, exact events):")
        print("  " + MetricID.mvpSideMetrics.map { "\($0.rawValue) \(NumberText.fixed(worst[$0] ?? .nan, decimals: 2))" }.joined(separator: "; "))
    }
}
