import Core
import TestSupport
import XCTest
@testable import PoseKit

/// TEMPORARY exploration (reviewer). Deleted before the review is finished.
final class ZZExploreTests: XCTestCase {
    private func who(_ frames: [PoseFrame], scene: Scene, others: [(Int) -> [JointName: Keypoint]?]) -> String {
        var runner = 0
        var other = [Int](repeating: 0, count: others.count)
        var unknown = 0
        for frame in frames {
            if scene.runner[frame.index]?.joints == frame.joints { runner += 1; continue }
            var found = false
            for (i, o) in others.enumerated() where o(frame.index) == frame.joints { other[i] += 1; found = true }
            if !found { unknown += 1 }
        }
        return "runner \(runner) others \(other) unknown \(unknown) of \(frames.count)"
    }

    func testE1BackgroundMoverLongerInView() throws {
        let run = try Runs.outdoor()
        let background = try Runs.treadmill(fps: 60, seconds: 9, seed: 31)
        for scale in [0.2, 0.3, 0.4, 0.5] {
            var scene = Scene(run: run)
            let small = People.moving(background, scale: scale, about: Vector2(x: 960, y: 540), offset: Vector2(x: 700, y: -330))
            scene.others = [small]
            let frames = RunnerTracker.runnerFrames(in: scene.observations)
            print("E1 scale \(scale):", who(frames, scene: scene, others: scene.others), "expected runner", scene.expectedRunnerFrames().count)
        }
    }

    func testE2SmallJitteryStaticBystander() throws {
        let run = try Runs.outdoor()
        for (height, noise) in [(120.0, 5.0), (150.0, 5.0), (120.0, 3.0), (200.0, 4.0), (100.0, 4.0)] {
            var scene = Scene(run: run)
            let small = People.jittering(feet: Vector2(x: 1500, y: 500), heightPixels: height, noisePixels: noise, frameCount: scene.frameCount, seed: 5)
            scene.others = [small]
            let frames = RunnerTracker.runnerFrames(in: scene.observations)
            var associator = TrackletAssociator(configuration: .init(), retainsRetired: true)
            for index in 0..<scene.frameCount {
                _ = associator.ingest([PoseFrame(index: index, timestamp: Double(index) / 60, joints: small(index) ?? [:])], at: Double(index) / 60)
            }
            let spreads = associator.allTracklets.map { $0.activity.lifetimeSpread ?? -1 }
            print("E2 h \(height) noise \(noise):", who(frames, scene: scene, others: scene.others), "spreads", spreads, "tracklets", associator.allTracklets.count)
        }
    }

    func testE3ForegroundPasserByOnTreadmill() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 9)
        var passer = SyntheticRunnerConfig.outdoorOutAndBack
        passer.fps = 60
        passer.passCount = 1
        passer.durationSeconds = 9
        passer.speedMetersPerSecond = 2.5
        passer.cadenceSPM = 163.5
        passer.contactTimeMs = 285
        passer.leadInSeconds = 3
        let passerRun = try SyntheticRunner(config: passer).generate()
        for scale in [1.5, 2.0, 2.5] {
            var scene = Scene(run: run)
            let big = People.moving(passerRun, scale: scale, about: Vector2(x: 960, y: 540), offset: Vector2(x: 0, y: 0))
            scene.others = [big]
            let frames = RunnerTracker.runnerFrames(in: scene.observations)
            let passerFrames = passerRun.track.frames.count
            print("E3 scale \(scale): passer frames \(passerFrames)", who(frames, scene: scene, others: scene.others), "expected runner", scene.expectedRunnerFrames().count)
            var tracker = RunnerTracker()
            let live = (0..<scene.frameCount).compactMap { tracker.update(people: scene.people(at: $0), timestamp: scene.timestamp($0)) }
            print("   live:", who(live, scene: scene, others: scene.others))
        }
    }

    /// Bystander larger: stands for most of the clip, then walks off.
    func testE8LargeBystanderWhoStandsThenWalksOff() throws {
        let run = try Runs.outdoor()
        var walker = SyntheticRunnerConfig.outdoorOutAndBack
        walker.fps = 60
        walker.passCount = 1
        walker.durationSeconds = 9
        walker.speedMetersPerSecond = 2.5
        walker.cadenceSPM = 163.5
        walker.contactTimeMs = 285
        walker.leadInSeconds = 0.25
        let walkerRun = try SyntheticRunner(config: walker).generate()
        let moving = People.moving(walkerRun, scale: 1.7, about: Vector2(x: 960, y: 540), offset: Vector2(x: 0, y: 60))
        // Find a frame of the walker around the middle of the picture, freeze there for `standFrames`, then let them walk on.
        let indices = walkerRun.track.frames.map(\.index)
        let mid = indices[indices.count / 3]
        for standFrames in [0, 120, 240, 360] {
            let person: (Int) -> [JointName: Keypoint]? = { index in
                if index < standFrames { return moving(mid) }
                return moving(mid + (index - standFrames))
            }
            var scene = Scene(run: run)
            scene.others = [person]
            let frames = RunnerTracker.runnerFrames(in: scene.observations)
            var associator = TrackletAssociator(configuration: .init(), retainsRetired: true)
            for index in 0..<scene.frameCount {
                _ = associator.ingest(person(index).map { [PoseFrame(index: index, timestamp: Double(index) / 60, joints: $0)] } ?? [], at: Double(index) / 60)
            }
            let info = associator.allTracklets.map { "(\($0.duration), spread \($0.activity.lifetimeSpread ?? -1), h \($0.meanHeight))" }
            print("E8 stand \(standFrames):", who(frames, scene: scene, others: scene.others), "expected runner", scene.expectedRunnerFrames().count, info)
        }
    }

    func testRunnerNumbers() throws {
        let run = try Runs.outdoor()
        var associator = TrackletAssociator(configuration: .init(), retainsRetired: true)
        for frame in run.track.frames { _ = associator.ingest([frame.bodyOnly], at: frame.timestamp) }
        for t in associator.allTracklets {
            print("outdoor runner tracklet: first \(t.firstTimestamp) dur \(t.duration) meanH \(t.meanHeight) spread \(t.activity.lifetimeSpread ?? -1)")
        }
    }
}
