import Core
import TestSupport
import XCTest
@testable import PoseKit

/// Whole-clip resolution (`RunnerTracker.runnerFrames`): the rule analysis uses.
final class RunnerTrackerClipTests: XCTestCase {
    /// A bystander standing close to the camera: about 520 px of joints against the outdoor runner's 305 px.
    private let largeBystander = (feet: Vector2(x: 1500, y: 1000), height: 560.0)

    func testAloneRunnerIsReturnedFrameForFrame() throws {
        for run in [try Runs.treadmill(), try Runs.outdoor()] {
            let scene = Scene(run: run)
            let frames = RunnerTracker.runnerFrames(in: scene.observations)
            XCTAssertEqual(frames, scene.expectedRunnerFrames(), "\(run.config.environment)")
            XCTAssertFalse(frames.isEmpty)
        }
    }

    /// "prefer the largest person … do not jump to a bystander": a bystander who is LARGER in the picture but
    /// stands still must not be taken for the runner, whichever order the detector lists people in.
    func testLargerButStaticBystanderIsNeverChosenOutdoors() throws {
        let run = try Runs.outdoor()
        for listedFirst in [false, true] {
            for jitter in [0.0, 3.0] {
                var scene = Scene(run: run)
                scene.othersListedFirst = listedFirst
                scene.others = [jitter == 0
                    ? People.still(feet: largeBystander.feet, heightPixels: largeBystander.height)
                    : People.jittering(feet: largeBystander.feet, heightPixels: largeBystander.height, noisePixels: jitter,
                                       frameCount: scene.frameCount, seed: 5)]
                let frames = RunnerTracker.runnerFrames(in: scene.observations)
                XCTAssertEqual(frames, scene.expectedRunnerFrames(), "listedFirst \(listedFirst), jitter \(jitter)")
            }
        }
    }

    func testLargerButStaticBystanderIsNeverChosenOnATreadmill() throws {
        // The treadmill runner's joints span about 545 px; this bystander's span about 820 px.
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = 60
        config.durationSeconds = 4
        config.imageSize = PixelSize(width: 1920, height: 1080)
        config.keypointNoisePixels = 1.5
        let run = try SyntheticRunner(config: config).generate()
        var scene = Scene(run: run)
        scene.others = [People.jittering(feet: Vector2(x: 400, y: 1040), heightPixels: 880, noisePixels: 2, frameCount: scene.frameCount, seed: 9)]
        scene.othersListedFirst = true
        XCTAssertEqual(RunnerTracker.runnerFrames(in: scene.observations), scene.expectedRunnerFrames())
    }

    /// With `prefersMovingPerson` off (standing calibration) movement is ignored and the largest person wins.
    func testLargestPersonWinsWhenMovementIsIgnored() throws {
        let run = try Runs.outdoor()
        var scene = Scene(run: run)
        let bystander = People.still(feet: largeBystander.feet, heightPixels: largeBystander.height)
        scene.others = [bystander]
        let frames = RunnerTracker.runnerFrames(in: scene.observations, configuration: .standingCalibration)
        XCTAssertEqual(frames.count, scene.frameCount)
        XCTAssertTrue(frames.allSatisfy { $0.joints == bystander(0) })
    }

    /// If nobody's legs move, the largest person is the answer (nothing better to go on).
    func testLargestPersonWinsWhenNobodyMoves() {
        let large = People.still(feet: Vector2(x: 600, y: 1000), heightPixels: 600)
        let small = People.still(feet: Vector2(x: 1300, y: 900), heightPixels: 300)
        for order in [[large, small], [small, large]] {
            let observations = (0..<120).map { index in
                RunnerTracker.Observation(timestamp: Double(index) / 60, people: order.compactMap { person in
                    person(index).map { PoseFrame(index: index, timestamp: Double(index) / 60, joints: $0) }
                })
            }
            let frames = RunnerTracker.runnerFrames(in: observations)
            XCTAssertEqual(frames.count, 120)
            XCTAssertTrue(frames.allSatisfy { $0.joints == large(0) })
        }
    }

    /// Runner leaves and re-enters: both passes are returned, nothing from the 1.5 s in between, in time order.
    func testRunnerWhoLeavesAndReEntersGivesBothPasses() throws {
        let run = try Runs.outdoor()
        guard run.truth.passes.count == 2 else { return XCTFail("expected two passes, found \(run.truth.passes.count)") }
        var scene = Scene(run: run)
        scene.others = [People.still(feet: largeBystander.feet, heightPixels: largeBystander.height)]
        let frames = RunnerTracker.runnerFrames(in: scene.observations)
        XCTAssertEqual(frames, scene.expectedRunnerFrames())
        // Both passes really are there: frames on either side of the gap.
        let gap = zip(frames, frames.dropFirst()).map { $1.timestamp - $0.timestamp }.max() ?? 0
        XCTAssertGreaterThan(gap, 1.0)
        XCTAssertEqual(frames.map(\.timestamp), frames.map(\.timestamp).sorted())
        let secondPassStart = run.track.frames[run.truth.passes[1].firstFrameIndex].timestamp
        XCTAssertGreaterThan(frames.filter { $0.timestamp >= secondPassStart }.count, 100)
    }

    func testThreePassesAreAllKept() throws {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = 60
        config.passCount = 3
        config.gapSeconds = 0.8
        config.durationSeconds = 12
        let run = try SyntheticRunner(config: config).generate()
        XCTAssertEqual(run.truth.passes.count, 3)
        let scene = Scene(run: run)
        XCTAssertEqual(RunnerTracker.runnerFrames(in: scene.observations), scene.expectedRunnerFrames())
    }

    /// Frames with nobody — a few dropped detections, a longer blackout, a whole empty lead-in — are tolerated.
    func testEmptyFramesAreTolerated() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 5)
        var scene = Scene(run: run)
        scene.blankFrames = Set([3, 4, 50, 120, 121, 122]).union(Set(180..<240))      // the last is a full second
        scene.others = [People.still(feet: Vector2(x: 300, y: 1000), heightPixels: 300)]
        var observations = scene.observations
        // Leading and trailing frames with nobody.
        observations.insert(RunnerTracker.Observation(timestamp: -0.5, people: []), at: 0)
        observations.append(RunnerTracker.Observation(timestamp: 100, people: []))
        let frames = RunnerTracker.runnerFrames(in: observations)
        XCTAssertEqual(frames, scene.expectedRunnerFrames())
        XCTAssertEqual(frames.count, scene.frameCount - scene.blankFrames.count)
    }

    func testClipWithNobodyGivesNoFrames() {
        XCTAssertEqual(RunnerTracker.runnerFrames(in: []), [])
        let empty = (0..<30).map { RunnerTracker.Observation(timestamp: Double($0) / 30, people: []) }
        XCTAssertEqual(RunnerTracker.runnerFrames(in: empty), [])
    }

    /// "the largest person WITH ENOUGH CONFIDENT JOINTS": a detection with too few joints at ≥ 0.3 is nobody.
    func testDetectionsWithTooFewConfidentJointsAreIgnored() throws {
        let run = try Runs.treadmill()
        let good = run.track.frames[0].bodyOnly
        var faint = good
        faint.joints = good.joints.mapValues { Keypoint(x: $0.x, y: $0.y, confidence: 0.29) }
        var sparse = good
        sparse.joints = good.joints.filter { [.nose, .neck, .root, .leftHip, .rightHip].contains($0.key) }
        XCTAssertTrue(RunnerTracker.isPerson(good))
        XCTAssertFalse(RunnerTracker.isPerson(faint))
        XCTAssertFalse(RunnerTracker.isPerson(sparse))
        var strict = RunnerTracker.Configuration()
        strict.minimumConfidentJoints = 20
        XCTAssertFalse(RunnerTracker.isPerson(good, configuration: strict))

        // A huge but faint "person" next to the runner changes nothing.
        var scene = Scene(run: run)
        let ghost = SyntheticBystander.standing(feet: Vector2(x: 300, y: 1060), heightPixels: 1000, confidence: 0.2).joints
        scene.others = [{ _ in ghost }]
        XCTAssertEqual(RunnerTracker.runnerFrames(in: scene.observations), scene.expectedRunnerFrames())
    }

    /// A second, smaller moving person in view at the same time (a runner further away) loses to the larger one.
    func testSmallerMovingPersonInTheBackgroundIsNotChosen() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 4)
        let other = try Runs.treadmill(fps: 60, seconds: 4, seed: 99)
        var scene = Scene(run: run)
        scene.others = [People.moving(other, scale: 0.55, about: Vector2(x: 960, y: 540), offset: Vector2(x: -620, y: -60))]
        for listedFirst in [false, true] {
            scene.othersListedFirst = listedFirst
            XCTAssertEqual(RunnerTracker.runnerFrames(in: scene.observations), scene.expectedRunnerFrames(), "listedFirst \(listedFirst)")
        }
    }

    /// Two people of similar size who both move cannot be told apart for certain (a documented limit), but they
    /// must never be MIXED: the track is one of them — the larger, in view for longer — from start to finish.
    func testTwoMovingPeopleOfSimilarSizeAreNeverMixed() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 4)
        let other = try Runs.treadmill(fps: 60, seconds: 4, seed: 99)
        var scene = Scene(run: run)
        scene.others = [People.moving(other, scale: 0.85, about: Vector2(x: 960, y: 540), offset: Vector2(x: -600, y: 0))]
        for listedFirst in [false, true] {
            scene.othersListedFirst = listedFirst
            let frames = RunnerTracker.runnerFrames(in: scene.observations)
            XCTAssertEqual(frames, scene.expectedRunnerFrames(), "listedFirst \(listedFirst)")
            XCTAssertEqual(Set(frames.map(\.index)).count, frames.count, "one pose per video frame")
        }
    }

    /// "keep following the same person by proximity": someone who turns up on the other side of the picture the
    /// moment the runner disappears is a different person, however similar in size.
    func testNewcomerFarAwayDoesNotContinueTheRunner() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 4)
        var scene = Scene(run: run)
        (120..<scene.frameCount).forEach { scene.runner[$0] = nil }
        // About 770 px (1.4 body heights) from the runner, about the runner's size, standing still.
        scene.others = [People.jittering(feet: Vector2(x: 1700, y: 1040), heightPixels: 600, noisePixels: 1.5,
                                         frameCount: scene.frameCount, seed: 4, visibleFrom: 120)]
        let frames = RunnerTracker.runnerFrames(in: scene.observations)
        XCTAssertEqual(frames.count, 120)
        XCTAssertEqual(frames, scene.expectedRunnerFrames())
    }

    /// … and so is someone much smaller who turns up exactly where the runner was (a person far behind).
    func testMuchSmallerNewcomerInTheSamePlaceDoesNotContinueTheRunner() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 4)
        var scene = Scene(run: run)
        (120..<scene.frameCount).forEach { scene.runner[$0] = nil }
        // Centred on the runner's position, less than a third of the runner's height, standing still.
        scene.others = [People.jittering(feet: Vector2(x: 960, y: 620), heightPixels: 170, noisePixels: 0.5,
                                         frameCount: scene.frameCount, seed: 4, visibleFrom: 120)]
        let frames = RunnerTracker.runnerFrames(in: scene.observations)
        XCTAssertEqual(frames.count, 120)
        XCTAssertEqual(frames, scene.expectedRunnerFrames())
    }

    /// When two people are indistinguishable by the rule (same size, same time, nobody moves) the answer is still
    /// the same whichever way the detector lists them: the one further left.
    func testATieDoesNotDependOnListingOrder() {
        let left = People.still(feet: Vector2(x: 500, y: 1000), heightPixels: 500)
        let right = People.still(feet: Vector2(x: 1400, y: 1000), heightPixels: 500)
        for order in [[left, right], [right, left]] {
            let observations = (0..<90).map { index in
                RunnerTracker.Observation(timestamp: Double(index) / 60, people: order.compactMap { person in
                    person(index).map { PoseFrame(index: index, timestamp: Double(index) / 60, joints: $0) }
                })
            }
            let frames = RunnerTracker.runnerFrames(in: observations)
            XCTAssertEqual(frames.count, 90)
            XCTAssertTrue(frames.allSatisfy { $0.joints == left(0) })

            var tracker = RunnerTracker()
            let live = observations.map { tracker.update(people: $0.people, timestamp: $0.timestamp) }
            XCTAssertTrue(live.allSatisfy { $0?.joints == left(0) })
        }
    }

    /// Detections whose timestamps do not move forward are ignored instead of confusing the tracker.
    func testObservationsOutOfTimeOrderAreIgnored() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 2)
        let scene = Scene(run: run)
        var observations = scene.observations
        let stale = RunnerTracker.Observation(timestamp: observations[10].timestamp, people: scene.people(at: 90))
        observations.insert(stale, at: 40)
        observations.insert(RunnerTracker.Observation(timestamp: .nan, people: scene.people(at: 91)), at: 60)
        XCTAssertEqual(RunnerTracker.runnerFrames(in: observations), scene.expectedRunnerFrames())
    }

    /// The poses come back untouched: same joints, index and timestamp, foot joints included when present.
    func testReturnedPosesAreExactlyTheOnesPassedIn() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        XCTAssertTrue(run.track.hasFootKeypoints)
        let observations = run.track.frames.map { RunnerTracker.Observation(timestamp: $0.timestamp, people: [$0]) }
        XCTAssertEqual(RunnerTracker.runnerFrames(in: observations), run.track.frames)
    }
}
