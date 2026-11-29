import Core
import FormlineResources
import Foundation

/// The synthetic clips committed under `Resources/Fixtures`. Each one is defined by a configuration, so the file
/// can always be regenerated and a test can prove the committed copy has not rotted.
///
/// Regenerate after an intended change to the generator:
/// `FORMLINE_WRITE_FIXTURES=1 swift test --filter FixtureTests` in `Packages/TestSupport`.
public enum SyntheticFixtures {
    /// One committed clip: its file and the configuration that regenerates it.
    public struct Fixture: Sendable, Equatable {
        /// Base name: the file is `Resources/Fixtures/<name>.json`.
        public let name: String
        /// One-line description, repeated in `manifest.json`.
        public let summary: String
        /// The configuration whose run is stored in the file.
        public let config: SyntheticRunnerConfig

        /// File name inside `Resources/Fixtures`.
        public var fileName: String { name + ".json" }
    }

    /// Keypoint coordinates in fixture files are rounded to this many decimals (0.1 px); confidences to two.
    public static let coordinateDecimals = 1

    /// Three seconds on a treadmill at 3.3 m/s, 120 fps, right side to the camera, mild detector noise,
    /// Vision joints only (no FootPose keypoints).
    public static let demoTreadmillClip: Fixture = {
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = 120
        config.durationSeconds = 3
        config.includeFootKeypoints = false
        config.keypointNoisePixels = 1.5
        config.farSideNoiseMultiplier = 1.5
        config.confidenceJitter = 0.03
        config.jointDropoutProbability = 0.01
        config.seed = 2026_01
        return Fixture(name: "demo-treadmill-clip",
                       summary: "Synthetic side-view treadmill clip: 3 s at 120 fps, 3.3 m/s, mild keypoint noise, with capture metadata and ground truth.",
                       config: config)
    }()

    /// An outdoor out-and-back at 3.3 m/s, 60 fps: two passes in opposite directions (right side, then left side),
    /// one second apart, in a frame 8 m wide.
    public static let demoOutdoorClip: Fixture = {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = 60
        config.pixelsPerMeter = 240
        config.gapSeconds = 1
        config.durationSeconds = 6.5
        config.includeFootKeypoints = false
        config.keypointNoisePixels = 1.5
        config.farSideNoiseMultiplier = 1.5
        config.confidenceJitter = 0.03
        config.jointDropoutProbability = 0.01
        config.seed = 2026_02
        return Fixture(name: "demo-outdoor-clip",
                       summary: "Synthetic side-view outdoor clip: out-and-back, two passes at 60 fps, 3.3 m/s, mild keypoint noise, with capture metadata and ground truth.",
                       config: config)
    }()

    /// Every fixture this package owns.
    public static let all: [Fixture] = [demoTreadmillClip, demoOutdoorClip]

    /// Builds the clip exactly as it is stored in the fixture file.
    public static func generate(_ fixture: Fixture) throws -> SyntheticClipFile {
        SyntheticClipFile(run: try SyntheticRunner(config: fixture.config).generate(), coordinateDecimals: coordinateDecimals)
    }

    /// Reads the committed fixture from the FormlineResources bundle.
    public static func load(_ fixture: Fixture) throws -> SyntheticClipFile {
        try SyntheticClipFile.decode(FormlineResources.fixtureData(named: fixture.name))
    }

    /// A frame source that replays the committed fixture.
    public static func frameSource(_ fixture: Fixture) throws -> SyntheticClipFrameSource {
        SyntheticClipFrameSource(clip: try load(fixture))
    }
}

extension SyntheticFixtures.Fixture {
    /// `SyntheticFixtures.demoTreadmillClip`, for call sites such as `SyntheticFixtures.load(.demoTreadmillClip)`.
    public static var demoTreadmillClip: SyntheticFixtures.Fixture { SyntheticFixtures.demoTreadmillClip }
    /// `SyntheticFixtures.demoOutdoorClip`.
    public static var demoOutdoorClip: SyntheticFixtures.Fixture { SyntheticFixtures.demoOutdoorClip }
}
