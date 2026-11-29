import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// TEMPORARY probe (reviewer): prints numbers, asserts nothing.
final class ReviewProbeTests: XCTestCase {
    static let metrics: [MetricID] = MetricID.mvpSideMetrics

    func fmt(_ value: Double?) -> String {
        guard let value else { return "   nil" }
        return String(repeating: " ", count: max(0, 7 - NumberText.fixed(value, decimals: 2).count)) + NumberText.fixed(value, decimals: 2)
    }

    func testProbeCleanPresets() throws {
        let bands = try ReviewHarness.bands()
        let presets: [(String, SyntheticRunnerConfig)] = [
            ("typical", .typical), ("overstrider", .overstrider), ("bouncy", .bouncy), ("stiff", .stiffLanding),
            ("forefoot", .forefoot), ("backLean", .backwardLean), ("slow", .slow), ("fast", .fast),
        ]
        for fps in [240.0, 120, 60] {
            for (name, preset) in presets {
                let config = ReviewHarness.clip(preset, fps: fps, environment: .treadmill)
                let smoothed = try ReviewHarness.measure(config, bands: bands)
                let raw = try ReviewHarness.measure(config, bands: bands, smooths: false)
                let direct = DirectReference(run: smoothed.run).values()
                print("== \(name) \(Int(fps)) fps")
                for metric in Self.metrics {
                    let truth = smoothed.truth(metric)
                    print("  \(metric.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) truth \(fmt(truth)) direct \(fmt(direct[metric])) engine \(fmt(smoothed.value(metric))) raw \(fmt(raw.value(metric))) err \(fmt(smoothed.error(metric))) rawErr \(fmt(raw.error(metric))) \(smoothed.tier(metric).rawValue)")
                }
            }
        }
    }

    func testProbeNoisy() throws {
        let bands = try ReviewHarness.bands()
        let presets: [(String, SyntheticRunnerConfig)] = [("typical", .typical), ("stiff", .stiffLanding), ("overstrider", .overstrider), ("bouncy", .bouncy)]
        let metrics: [MetricID] = [.footLandingDistance, .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion, .trunkLean, .verticalOscillation, .footStrikeAngle]
        for noise in [2.5, 5.0] {
            for fps in [240.0, 120, 60] {
                for (name, preset) in presets {
                    var errors: [String: [MetricID: [Double]]] = ["A": [:], "B": [:], "ii": [:]]
                    for seed in 1...6 {
                        var config = ReviewHarness.clip(preset, fps: fps, environment: .treadmill, seconds: 6)
                        config.keypointNoisePixels = noise
                        config.farSideNoiseMultiplier = 1.5
                        config.confidenceJitter = 0.05
                        config.jointDropoutProbability = 0.02
                        config.frameDropoutProbability = 0.01
                        config.seed = UInt64(seed)
                        let a = try ReviewHarness.measure(config, bands: bands)
                        let b = try ReviewHarness.measure(config, bands: bands, smooths: false)
                        let ii = try ReviewHarness.measure(config, bands: bands, settings: MetricsEngine.Settings(lowPassesHipHeight: false))
                        for metric in metrics {
                            if let e = a.error(metric) { errors["A", default: [:]][metric, default: []].append(e) }
                            if let e = b.error(metric) { errors["B", default: [:]][metric, default: []].append(e) }
                            if let e = ii.error(metric) { errors["ii", default: [:]][metric, default: []].append(e) }
                        }
                    }
                    func stat(_ v: [Double]?) -> String {
                        guard let v, !v.isEmpty else { return "      nil       " }
                        let mean = v.reduce(0, +) / Double(v.count)
                        let worst = v.map { abs($0) }.max() ?? 0
                        return "\(fmt(mean))/\(fmt(worst))"
                    }
                    print("== noise \(noise) \(name) \(Int(fps)) fps   (mean/worst)  A=1€+SG   B=raw   ii=1€ no LP")
                    for metric in metrics {
                        print("  \(metric.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) A \(stat(errors["A"]?[metric]))  B \(stat(errors["B"]?[metric]))  ii \(stat(errors["ii"]?[metric]))")
                    }
                }
            }
        }
    }

    func testProbeBounceSweep() throws {
        let bands = try ReviewHarness.bands()
        for environment in [CaptureEnvironment.treadmill, .outdoor] {
            for fps in [240.0, 120, 60] {
                for bounce in [6.0, 9, 12, 14] {
                    var base = SyntheticRunnerConfig.bouncy
                    base.verticalOscillationCm = bounce
                    let config = ReviewHarness.clip(base, fps: fps, environment: environment)
                    let i = try ReviewHarness.measure(config, bands: bands)
                    let ii = try ReviewHarness.measure(config, bands: bands, settings: MetricsEngine.Settings(lowPassesHipHeight: false))
                    let iii = try ReviewHarness.measure(config, bands: bands, smooths: false)
                    let iv = try ReviewHarness.measure(config, bands: bands, smooths: false, settings: MetricsEngine.Settings(lowPassesHipHeight: false))
                    print("bounce \(environment.rawValue) \(Int(fps)) fps VO \(bounce): truth \(fmt(i.truth(.verticalOscillation))) i(1€+LP) \(fmt(i.error(.verticalOscillation))) ii(1€) \(fmt(ii.error(.verticalOscillation))) iii(raw+LP) \(fmt(iii.error(.verticalOscillation))) iv(raw) \(fmt(iv.error(.verticalOscillation)))")
                }
            }
        }
    }
}
