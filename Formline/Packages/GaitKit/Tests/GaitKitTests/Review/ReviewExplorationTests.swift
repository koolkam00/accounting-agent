import Core
import GaitKit
import TestSupport
import XCTest

/// TEMPORARY exploration (prints only).
final class ReviewExplorationTests: XCTestCase {
    func rejections(_ analysis: GaitAnalysis) -> String {
        var counts: [String: Int] = [:]
        for step in analysis.steps { counts[step.rejection?.rawValue ?? "valid", default: 0] += 1 }
        return counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    }

    func report(_ label: String, _ config: SyntheticRunnerConfig, seeds: [UInt64] = [11, 22, 33]) throws {
        var contact = ReviewTally()
        var toeOff = ReviewTally()
        var counts: [String: Int] = [:]
        var rejectedFrames = 0
        var frames = 0
        for seed in seeds {
            var seeded = config
            seeded.seed = seed
            let run = try ReviewClips.generate(seeded)
            let analysis = ReviewClips.analyze(run)
            contact.add(ReviewAudit.tally(.initialContact, analysis: analysis, run: run))
            toeOff.add(ReviewAudit.tally(.toeOff, analysis: analysis, run: run))
            for step in analysis.steps { counts[step.rejection?.rawValue ?? "valid", default: 0] += 1 }
            rejectedFrames += analysis.rejectedFrameIndices.count
            frames += run.track.frames.count
        }
        print("\(label)\n    IC \(contact.row(fps: config.fps))\n    TO \(toeOff.row(fps: config.fps))\n    steps: \(counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")) | rejected frames \(rejectedFrames)/\(frames)")
    }

    func testExploreNoise() throws {
        for mode in ReviewClips.Mode.allCases {
            for environment in ReviewClips.environments {
                for fps in ReviewClips.frameRates {
                    for (noise, far) in [(2.5, 1.5), (4.0, 1.5), (6.0, 2.0)] {
                        var config = ReviewClips.placed(.typical, fps: fps, environment: environment, mode: mode)
                        config.keypointNoisePixels = noise
                        config.farSideNoiseMultiplier = far
                        config.confidenceJitter = 0.05
                        config.jointDropoutProbability = 0.02
                        config.frameDropoutProbability = 0.01
                        try report("NOISE \(mode.rawValue) \(environment.rawValue) \(Int(fps)) noise \(noise)x\(far)", config)
                    }
                }
            }
        }
    }

    func testExploreFarConfidenceAndDropouts() throws {
        for mode in ReviewClips.Mode.allCases {
            for environment in ReviewClips.environments {
                for fps in ReviewClips.frameRates {
                    var low = ReviewClips.placed(.typical, fps: fps, environment: environment, mode: mode)
                    low.farConfidence = 0.40
                    low.occlusionDipDepth = 0.6
                    low.keypointNoisePixels = 1.5
                    low.farSideNoiseMultiplier = 2
                    low.confidenceJitter = 0.05
                    try report("FARCONF \(mode.rawValue) \(environment.rawValue) \(Int(fps))", low)
                    for dropout in [0.05, 0.10, 0.20] {
                        var config = ReviewClips.placed(.typical, fps: fps, environment: environment, mode: mode)
                        config.frameDropoutProbability = dropout
                        try report("DROPOUT \(dropout) \(mode.rawValue) \(environment.rawValue) \(Int(fps))", config)
                    }
                }
            }
        }
    }
}
