import Core
import Foundation
import TestSupport
@testable import PoseKit

/// A clip with several people in it, built from a synthetic run plus extra people, for tracker tests.
struct Scene {
    var fps: Double
    var frameCount: Int
    /// The runner by video frame index (absent = not detected in that frame).
    var runner: [Int: PoseFrame]
    /// Other people: joints by video frame index (`nil` = not in the picture).
    var others: [(Int) -> [JointName: Keypoint]?] = []
    /// List the other people before the runner (detectors make no promise about order).
    var othersListedFirst = false
    /// Video frames in which the detector finds nobody at all.
    var blankFrames: Set<Int> = []

    init(run: SyntheticRun) {
        fps = run.config.fps
        frameCount = run.config.frameCount
        runner = Dictionary(uniqueKeysWithValues: run.track.frames.map { ($0.index, $0.bodyOnly) })
    }

    func timestamp(_ index: Int) -> TimeInterval { Double(index) / fps }

    func people(at index: Int) -> [PoseFrame] {
        guard !blankFrames.contains(index) else { return [] }
        let extra: [PoseFrame] = others.compactMap { person in
            person(index).map { PoseFrame(index: index, timestamp: timestamp(index), joints: $0) }
        }
        let main: [PoseFrame] = runner[index].map { [$0] } ?? []
        return othersListedFirst ? extra + main : main + extra
    }

    var observations: [RunnerTracker.Observation] {
        (0..<frameCount).map { RunnerTracker.Observation(timestamp: timestamp($0), people: people(at: $0)) }
    }

    /// The runner's frames that the tracker can be expected to return: detected, not blanked, and with enough
    /// confident joints to count as a person.
    func expectedRunnerFrames(_ configuration: RunnerTracker.Configuration = .init()) -> [PoseFrame] {
        (0..<frameCount).compactMap { index in
            guard !blankFrames.contains(index), let frame = runner[index], RunnerTracker.isPerson(frame, configuration: configuration) else { return nil }
            return frame
        }
    }
}

enum People {
    /// A person standing perfectly still for the whole clip.
    static func still(feet: Vector2, heightPixels: Double, confidence: Double = 0.7) -> (Int) -> [JointName: Keypoint]? {
        let joints = SyntheticBystander.standing(feet: feet, heightPixels: heightPixels, confidence: confidence).joints
        return { _ in joints }
    }

    /// A person standing still whose keypoints jitter like a real detector's (seeded, the same on every call).
    static func jittering(feet: Vector2, heightPixels: Double, noisePixels: Double, frameCount: Int, seed: UInt64,
                          visibleFrom firstFrame: Int = 0) -> (Int) -> [JointName: Keypoint]? {
        let clean = SyntheticBystander.standing(feet: feet, heightPixels: heightPixels).joints
        var generator = SeededGenerator(seed: seed)
        var frames: [[JointName: Keypoint]] = []
        for _ in 0..<frameCount {
            var joints: [JointName: Keypoint] = [:]
            for name in JointName.allCases {
                guard let keypoint = clean[name] else { continue }
                joints[name] = Keypoint(x: keypoint.x + generator.nextGaussian(mean: 0, standardDeviation: noisePixels),
                                        y: keypoint.y + generator.nextGaussian(mean: 0, standardDeviation: noisePixels),
                                        confidence: keypoint.confidence)
            }
            frames.append(joints)
        }
        return { index in index >= firstFrame && index < frames.count ? frames[index] : nil }
    }

    /// Another run's figure shrunk about a point and moved — a second moving person further from the camera.
    static func moving(_ run: SyntheticRun, scale: Double, about anchor: Vector2, offset: Vector2) -> (Int) -> [JointName: Keypoint]? {
        let byIndex = Dictionary(uniqueKeysWithValues: run.track.frames.map { ($0.index, $0.bodyOnly.joints) })
        return { index in
            byIndex[index].map { joints in
                joints.mapValues { keypoint in
                    Keypoint(x: anchor.x + (keypoint.x - anchor.x) * scale + offset.x,
                             y: anchor.y + (keypoint.y - anchor.y) * scale + offset.y, confidence: keypoint.confidence)
                }
            }
        }
    }
}

enum Runs {
    static func treadmill(fps: Double = 60, seconds: Double = 4, noise: Double = 1.5, seed: UInt64 = 11) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = fps
        config.durationSeconds = seconds
        config.keypointNoisePixels = noise
        config.seed = seed
        return try SyntheticRunner(config: config).generate()
    }

    /// Two passes in opposite directions, 1.5 s apart, in a 1920 × 1080 frame 10 m wide.
    static func outdoor(fps: Double = 60, noise: Double = 1.5, passCount: Int = 2, seed: UInt64 = 12) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = fps
        config.passCount = passCount
        config.durationSeconds = 9
        config.keypointNoisePixels = noise
        config.seed = seed
        return try SyntheticRunner(config: config).generate()
    }
}
