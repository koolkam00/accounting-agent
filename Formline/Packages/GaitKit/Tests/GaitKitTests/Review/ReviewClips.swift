import Core
import Foundation
import GaitKit
import TestSupport

/// Clips for the independent review harness. Everything here goes through the PUBLIC API of GaitKit and
/// TestSupport only (no `@testable`), and none of the author's test helpers are used.
enum ReviewClips {
    enum Mode: String, CaseIterable, Sendable {
        case ankle
        case footPose
    }

    struct Named: Sendable {
        var name: String
        var config: SyntheticRunnerConfig
    }

    /// Clean runners: the five the author's grid uses plus three it does not (bouncy, stiff landing, backward lean).
    static var cleanRunners: [Named] {
        [Named(name: "typical", config: .typical), Named(name: "overstrider", config: .overstrider),
         Named(name: "forefoot", config: .forefoot), Named(name: "slow", config: .slow), Named(name: "fast", config: .fast),
         Named(name: "bouncy", config: .bouncy), Named(name: "stiffLanding", config: .stiffLanding),
         Named(name: "backwardLean", config: .backwardLean)]
    }

    static let frameRates: [Double] = [60, 120, 240]
    static let environments: [CaptureEnvironment] = [.treadmill, .outdoor]

    /// Places a runner in the review grid: 8 s on the treadmill, an out-and-back outdoors.
    static func placed(_ base: SyntheticRunnerConfig, fps: Double, environment: CaptureEnvironment, mode: Mode,
                       seed: UInt64? = nil) -> SyntheticRunnerConfig {
        var config = base
        config.fps = fps
        config.environment = environment
        config.includeFootKeypoints = mode == .footPose
        switch environment {
        case .treadmill:
            config.durationSeconds = 8
        case .outdoor:
            config.passCount = 2
            config.alternatingDirections = true
            config.durationSeconds = 10
        }
        if let seed { config.seed = seed }
        return config
    }

    static func generate(_ config: SyntheticRunnerConfig) throws -> SyntheticRun {
        try SyntheticRunner(config: config).generate()
    }

    static func analyze(_ run: SyntheticRun, configuration: GaitConfiguration = GaitConfiguration()) -> GaitAnalysis {
        GaitAnalyzer(configuration: configuration).analyze(GaitInput(track: run.track, capture: run.capture, profile: run.profile))
    }

    static func analyze(track: PoseTrack, capture: CaptureMetadata, profile: RunnerProfile,
                        configuration: GaitConfiguration = GaitConfiguration()) -> GaitAnalysis {
        GaitAnalyzer(configuration: configuration).analyze(GaitInput(track: track, capture: capture, profile: profile))
    }

    // MARK: Track surgery (written for the review; not shared with the author's `TrackEditing`)

    /// Rotates every keypoint about the image centre by `degrees` (positive turns +x towards +y) and returns the
    /// gravity vector of a level camera rotated the same way.
    static func rotated(_ track: PoseTrack, degrees: Double) -> (track: PoseTrack, gravityDown: Vector2) {
        let angle = degrees * Double.pi / 180
        let cosine = cos(angle)
        let sine = sin(angle)
        let centreX = track.imageSize.width / 2
        let centreY = track.imageSize.height / 2
        var copy = track
        for frameIndex in copy.frames.indices {
            var joints: [JointName: Keypoint] = [:]
            for (name, keypoint) in copy.frames[frameIndex].joints {
                let dx = keypoint.x - centreX
                let dy = keypoint.y - centreY
                joints[name] = Keypoint(x: centreX + dx * cosine - dy * sine, y: centreY + dx * sine + dy * cosine,
                                        confidence: keypoint.confidence)
            }
            copy.frames[frameIndex].joints = joints
        }
        return (copy, Vector2(x: -sine, y: cosine))
    }

    /// Turns a level treadmill track into the overground clip of the same gait: the picture is shifted by
    /// `velocity × t`, so the belt stands still and the runner travels. `velocity` is in pixels per second,
    /// positive towards image-right.
    static func carried(_ track: PoseTrack, atPixelsPerSecond velocity: Double) -> PoseTrack {
        var copy = track
        for frameIndex in copy.frames.indices {
            let shift = velocity * copy.frames[frameIndex].timestamp
            for (name, keypoint) in copy.frames[frameIndex].joints {
                copy.frames[frameIndex].joints[name] = Keypoint(x: keypoint.x + shift, y: keypoint.y, confidence: keypoint.confidence)
            }
        }
        return copy
    }

    /// The runner stops: from `time` on every frame repeats the pose of the last frame before it, with a little
    /// seeded detector jitter so the frames are not bit-identical.
    static func frozen(_ track: PoseTrack, from time: TimeInterval, jitterPixels: Double, seed: UInt64) -> PoseTrack {
        var copy = track
        guard let last = track.frames.last(where: { $0.timestamp < time }) else { return track }
        var generator = SeededGenerator(seed: seed)
        for frameIndex in copy.frames.indices where copy.frames[frameIndex].timestamp >= time {
            var joints: [JointName: Keypoint] = [:]
            for name in JointName.allCases {
                guard let keypoint = last.joints[name] else { continue }
                joints[name] = Keypoint(x: keypoint.x + generator.nextGaussian(mean: 0, standardDeviation: jitterPixels),
                                        y: keypoint.y + generator.nextGaussian(mean: 0, standardDeviation: jitterPixels),
                                        confidence: keypoint.confidence)
            }
            copy.frames[frameIndex].joints = joints
        }
        return copy
    }

    /// Picks frames out of a densely sampled track so that the result has the nominal rate `fps` but timestamps
    /// that wander by up to ±`jitterSteps` dense frames (kinematically exact: every kept frame is a true pose at
    /// its own timestamp).
    static func unevenlySampled(_ dense: PoseTrack, fps: Double, jitterSteps: Int, seed: UInt64) -> PoseTrack {
        let stride = max(1, Int((dense.nominalFPS / fps).rounded()))
        var generator = SeededGenerator(seed: seed)
        var frames: [PoseFrame] = []
        var position = jitterSteps
        var output = 0
        while position < dense.frames.count {
            let span = 2 * jitterSteps + 1
            let offset = Int(generator.next() % UInt64(span)) - jitterSteps
            let chosen = min(dense.frames.count - 1, max(0, position + offset))
            var frame = dense.frames[chosen]
            frame.index = output
            if frames.last.map({ $0.timestamp < frame.timestamp }) ?? true {
                frames.append(frame)
                output += 1
            }
            position += stride
        }
        return PoseTrack(frames: frames, nominalFPS: fps, imageSize: dense.imageSize, hasFootKeypoints: dense.hasFootKeypoints,
                         source: dense.source)
    }

    /// Removes runs of `length` consecutive frames, one run every `period` frames (burst dropouts).
    static func withBurstDropouts(_ track: PoseTrack, length: Int, period: Int, phase: Int = 0) -> PoseTrack {
        var copy = track
        copy.frames = track.frames.enumerated().filter { ($0.offset + phase) % period >= length }.map(\.element)
        return copy
    }
}
