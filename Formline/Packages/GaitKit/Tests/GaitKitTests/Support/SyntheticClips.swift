import Core
import Foundation
import TestSupport
@testable import GaitKit

/// The synthetic clips the suite runs on: the grid the GaitKit task prescribes.
enum SyntheticClips {
    struct Preset: Sendable {
        var name: String
        var config: SyntheticRunnerConfig
        /// Detector noise and dropouts: judged against looser, separately stated bounds.
        var isNoisy: Bool
    }

    static let yawDegrees = 10.0

    static let presets: [Preset] = [
        Preset(name: "typical", config: .typical, isNoisy: false),
        Preset(name: "overstrider", config: .overstrider, isNoisy: false),
        Preset(name: "forefoot", config: .forefoot, isNoisy: false),
        Preset(name: "slow", config: .slow, isNoisy: false),
        Preset(name: "fast", config: .fast, isNoisy: false),
        Preset(name: "noisy", config: .noisy, isNoisy: true),
        Preset(name: "yawed", config: .yawed(degrees: yawDegrees), isNoisy: false),
    ]

    static let frameRates: [Double] = [60, 120, 240]
    static let environments: [CaptureEnvironment] = [.treadmill, .outdoor]

    /// A preset placed in the grid. Treadmill clips are shortened to 6 s (about 17 contacts); outdoor clips keep
    /// the default 10 s, which holds an out-and-back (two passes in opposite directions) at every preset speed.
    static func config(_ preset: SyntheticRunnerConfig, fps: Double, environment: CaptureEnvironment, footKeypoints: Bool,
                       seed: UInt64? = nil) -> SyntheticRunnerConfig {
        var config = preset
        config.fps = fps
        config.environment = environment
        config.includeFootKeypoints = footKeypoints
        switch environment {
        case .treadmill:
            config.durationSeconds = 6
        case .outdoor:
            config.passCount = 2
            config.alternatingDirections = true
        }
        if let seed { config.seed = seed }
        return config
    }

    static func run(_ config: SyntheticRunnerConfig) throws -> SyntheticRun {
        try SyntheticRunner(config: config).generate()
    }

    static func input(_ run: SyntheticRun, flags: FeatureFlags = .defaults) -> GaitInput {
        GaitInput(track: run.track, capture: run.capture, profile: run.profile, flags: flags)
    }

    static func analyze(_ run: SyntheticRun, configuration: GaitConfiguration = GaitConfiguration(), flags: FeatureFlags = .defaults) -> GaitAnalysis {
        GaitAnalyzer(configuration: configuration).analyze(input(run, flags: flags))
    }

    /// A short clean treadmill clip for tests that only need "some running".
    static func treadmill(fps: Double = 120, seconds: TimeInterval = 4, footKeypoints: Bool = false,
                          _ adjust: (inout SyntheticRunnerConfig) -> Void = { _ in }) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.typical
        config.fps = fps
        config.durationSeconds = seconds
        config.includeFootKeypoints = footKeypoints
        adjust(&config)
        return try run(config)
    }

    static func outdoor(fps: Double = 120, footKeypoints: Bool = false,
                        _ adjust: (inout SyntheticRunnerConfig) -> Void = { _ in }) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = fps
        config.includeFootKeypoints = footKeypoints
        adjust(&config)
        return try run(config)
    }
}
