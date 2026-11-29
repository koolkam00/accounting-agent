import Core
import TestSupport
import XCTest
@testable import PoseKit

/// Frame-by-frame tracking (`RunnerTracker.update`): what capture gates see while the clip is still being filmed.
final class RunnerTrackerLiveTests: XCTestCase {
    /// Runs a scene through a live tracker and returns what it answered for every video frame.
    private func follow(_ scene: Scene, configuration: RunnerTracker.Configuration = .init()) -> [PoseFrame?] {
        var tracker = RunnerTracker(configuration: configuration)
        return (0..<scene.frameCount).map { tracker.update(people: scene.people(at: $0), timestamp: scene.timestamp($0)) }
    }

    func testAloneRunnerIsFollowedInEveryFrame() throws {
        let scene = Scene(run: try Runs.treadmill())
        let answers = follow(scene)
        XCTAssertEqual(answers.compactMap { $0 }, scene.expectedRunnerFrames())
        XCTAssertEqual(answers.filter { $0 == nil }.count, 0)
    }

    /// Frames with nobody: the answer is `nil` for them and the same person is picked up again afterwards.
    func testEmptyFramesAnswerNilAndTrackingResumes() throws {
        var scene = Scene(run: try Runs.treadmill(fps: 60, seconds: 4))
        scene.blankFrames = Set([0, 1, 30, 31, 32]).union(Set(100..<160))     // the last hole is a full second
        var tracker = RunnerTracker()
        for index in 0..<scene.frameCount {
            let answer = tracker.update(people: scene.people(at: index), timestamp: scene.timestamp(index))
            if scene.blankFrames.contains(index) {
                XCTAssertNil(answer, "frame \(index)")
            } else {
                XCTAssertEqual(answer, scene.runner[index], "frame \(index)")
            }
            // A short hole keeps the person; after more than `maximumGapSeconds` nobody is followed any more.
            if index == 32 { XCTAssertTrue(tracker.isFollowing) }
            if index == 159 { XCTAssertFalse(tracker.isFollowing) }
        }
    }

    /// A larger bystander walks into view and stops while the runner is being followed: the tracker does not jump.
    func testDoesNotJumpToALargerBystanderWhoAppearsLater() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 5)
        var scene = Scene(run: run)
        scene.others = [People.jittering(feet: Vector2(x: 380, y: 1040), heightPixels: 900, noisePixels: 2,
                                         frameCount: scene.frameCount, seed: 3, visibleFrom: 90)]
        for listedFirst in [false, true] {
            scene.othersListedFirst = listedFirst
            let answers = follow(scene)
            XCTAssertEqual(answers.compactMap { $0 }, scene.expectedRunnerFrames(), "listedFirst \(listedFirst)")
        }
    }

    /// Continuity: another MOVING person who is somewhat larger (15 % here) arrives while the runner is being
    /// followed. Size alone, short of a clear difference, does not take the runner away.
    func testDoesNotJumpToAnotherMovingPersonOfSimilarSize() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 4)
        let other = try Runs.treadmill(fps: 60, seconds: 4, seed: 99)
        var scene = Scene(run: run)
        let larger = People.moving(other, scale: 1.15, about: Vector2(x: 960, y: 540), offset: Vector2(x: -640, y: 0))
        scene.others = [{ index in index >= 60 ? larger(index) : nil }]
        for listedFirst in [false, true] {
            scene.othersListedFirst = listedFirst
            XCTAssertEqual(follow(scene).compactMap { $0 }, scene.expectedRunnerFrames(), "listedFirst \(listedFirst)")
        }
        // The whole-clip rule agrees: the runner was in view for longer.
        XCTAssertEqual(RunnerTracker.runnerFrames(in: scene.observations), scene.expectedRunnerFrames())
    }

    /// The runner drops out for a few frames right next to a bystander: the bystander is not taken as a stand-in.
    func testDoesNotJumpToABystanderWhileTheRunnerIsBrieflyLost() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 4)
        var scene = Scene(run: run)
        let lost = Set(100..<115)                                              // a quarter of a second
        lost.forEach { scene.runner[$0] = nil }
        scene.others = [People.still(feet: Vector2(x: 1150, y: 1000), heightPixels: 400)]      // smaller than the runner
        let answers = follow(scene)
        for index in 0..<scene.frameCount {
            if lost.contains(index) {
                XCTAssertNil(answers[index], "frame \(index)")
            } else {
                XCTAssertEqual(answers[index], scene.runner[index], "frame \(index)")
            }
        }
    }

    /// The live view of "bystander larger but static", outdoors with two passes:
    /// until anyone has moved the largest person is all there is to go on; once the runner's legs are seen moving
    /// the runner is followed; and when the runner has left, the bystander does NOT become the runner.
    func testLargerStaticBystanderOutdoorsLive() throws {
        let run = try Runs.outdoor()
        var scene = Scene(run: run)
        let bystander = People.still(feet: Vector2(x: 1500, y: 1000), heightPixels: 560)
        scene.others = [bystander]
        scene.othersListedFirst = true
        let answers = follow(scene)

        let passes = run.truth.passes.map { (start: run.track.frames[$0.firstFrameIndex].index, end: run.track.frames[$0.lastFrameIndex].index) }
        guard passes.count == 2 else { return XCTFail("expected two passes, found \(passes.count)") }
        let settle = Int(0.35 * scene.fps)      // time allowed to see that the runner's legs move
        // Before the runner arrives, the bystander is the only person there is.
        XCTAssertEqual(answers[0]?.joints, bystander(0))
        // First pass, once settled: always the runner, never the bystander.
        for index in (passes[0].start + settle)...passes[0].end where scene.runner[index].map({ RunnerTracker.isPerson($0) }) == true {
            XCTAssertEqual(answers[index], scene.runner[index], "frame \(index)")
        }
        // Between the passes (after the 0.5 s grace period): nobody. The bystander is known to be standing still.
        let graceEnd = passes[0].end + Int(0.5 * scene.fps) + 2
        XCTAssertLessThan(graceEnd, passes[1].start)
        for index in graceEnd..<passes[1].start {
            XCTAssertNil(answers[index], "frame \(index)")
        }
        // Second pass: the runner from the first frame in which they count as a person, with no settling time.
        var followedInSecondPass = 0
        for index in passes[1].start...passes[1].end where scene.runner[index].map({ RunnerTracker.isPerson($0) }) == true {
            XCTAssertEqual(answers[index], scene.runner[index], "frame \(index)")
            followedInSecondPass += 1
        }
        XCTAssertGreaterThan(followedInSecondPass, 100)
        // And after the runner has gone for good: nobody again.
        XCTAssertNil(answers[scene.frameCount - 1])
    }

    /// "prefer the largest person": someone small who is moving in the background the whole time (and so is
    /// followed while nobody else is there) gives way to the runner on every pass, within about a third of a second.
    func testRunnerTakesOverFromAMuchSmallerMovingPersonOnEveryPass() throws {
        let run = try Runs.outdoor()
        let background = try Runs.treadmill(fps: 60, seconds: 9, seed: 31)
        var scene = Scene(run: run)
        // About 165 px of joints against the runner's 305 px, legs moving, in view from the first frame to the last.
        let small = People.moving(background, scale: 0.3, about: Vector2(x: 960, y: 540), offset: Vector2(x: 700, y: -330))
        scene.others = [small]
        let answers = follow(scene)
        let passes = run.truth.passes.map { (start: run.track.frames[$0.firstFrameIndex].index, end: run.track.frames[$0.lastFrameIndex].index) }
        guard passes.count == 2 else { return XCTFail("expected two passes, found \(passes.count)") }
        XCTAssertEqual(answers[0]?.joints, small(0), "alone in the picture, the small person is all there is")
        let settle = Int(0.35 * scene.fps)
        for pass in passes {
            var followed = 0
            for index in (pass.start + settle)...pass.end where scene.runner[index].map({ RunnerTracker.isPerson($0) }) == true {
                XCTAssertEqual(answers[index], scene.runner[index], "frame \(index)")
                followed += 1
            }
            XCTAssertGreaterThan(followed, 100)
        }
        // The reverse never happens: with the runner followed, the small person does not take over.
        XCTAssertFalse((passes[0].start + settle...passes[0].end).contains { answers[$0]?.joints == small($0) })
    }

    /// Standing calibration: the runner stands still on purpose while someone walks past in the background.
    /// With `.standingCalibration` the passer-by cannot take over; with the default they would.
    func testStandingCalibrationConfigurationIgnoresAMovingPasserBy() throws {
        let passerBy = try Runs.outdoor(passCount: 1)
        var scene = Scene(run: passerBy)
        let passerByFrames = scene.runner
        // The subject stands in the middle, larger than the passer-by.
        let subject = People.jittering(feet: Vector2(x: 960, y: 1040), heightPixels: 800, noisePixels: 1.5, frameCount: scene.frameCount, seed: 21)
        scene.others = [subject]

        let calibrated = follow(scene, configuration: .standingCalibration)
        XCTAssertEqual(calibrated.compactMap { $0?.joints }, (0..<scene.frameCount).compactMap { subject($0) })

        let analysing = follow(scene)
        let tookOver = (0..<scene.frameCount).contains { index in analysing[index] != nil && analysing[index] == passerByFrames[index] }
        XCTAssertTrue(tookOver, "with the default configuration a moving person outranks a still one")
    }

    /// The live answer never depends on the order in which the detector lists people.
    func testListingOrderDoesNotChangeTheAnswer() throws {
        let run = try Runs.outdoor()
        var scene = Scene(run: run)
        scene.others = [People.still(feet: Vector2(x: 1500, y: 1000), heightPixels: 560),
                        People.still(feet: Vector2(x: 300, y: 950), heightPixels: 560)]
        let runnerFirst = follow(scene)
        scene.othersListedFirst = true
        XCTAssertEqual(follow(scene), runnerFirst)
    }

    func testFramesThatDoNotMoveForwardInTimeAreIgnored() throws {
        let scene = Scene(run: try Runs.treadmill(fps: 60, seconds: 1))
        var tracker = RunnerTracker()
        XCTAssertNotNil(tracker.update(people: scene.people(at: 5), timestamp: scene.timestamp(5)))
        XCTAssertNil(tracker.update(people: scene.people(at: 5), timestamp: scene.timestamp(5)))
        XCTAssertNil(tracker.update(people: scene.people(at: 4), timestamp: scene.timestamp(4)))
        XCTAssertNil(tracker.update(people: scene.people(at: 6), timestamp: .nan))
        XCTAssertEqual(tracker.update(people: scene.people(at: 6), timestamp: scene.timestamp(6)), scene.runner[6])
    }

    func testResetForgetsEveryone() throws {
        let scene = Scene(run: try Runs.treadmill(fps: 60, seconds: 1))
        var tracker = RunnerTracker()
        _ = tracker.update(people: scene.people(at: 10), timestamp: scene.timestamp(10))
        XCTAssertTrue(tracker.isFollowing)
        tracker.reset()
        XCTAssertFalse(tracker.isFollowing)
        // After a reset, earlier timestamps are fine again.
        XCTAssertEqual(tracker.update(people: scene.people(at: 2), timestamp: scene.timestamp(2)), scene.runner[2])
    }

    /// The numbers the heuristic rests on, measured on the synthetic runner, so a change to either shows up here:
    /// a runner's legs read well above the 0.07 threshold at every speed and frame rate, quickly; a standing
    /// person with realistic jitter reads well below it.
    func testLimbSpreadSeparatesRunnersFromPeopleStandingStill() throws {
        let configuration = RunnerTracker.Configuration()
        for speed in [2.5, 3.3, 5.0] {
            for fps in [30.0, 60, 240] {
                var config = SyntheticRunnerConfig.treadmill(beltSpeed: speed)
                config.fps = fps
                config.durationSeconds = 4
                config.keypointNoisePixels = 2.5
                config.farSideNoiseMultiplier = 1.5
                let run = try SyntheticRunner(config: config).generate()
                var associator = TrackletAssociator(configuration: configuration, retainsRetired: true)
                var movingAfter: TimeInterval?
                for frame in run.track.frames {
                    _ = associator.ingest([frame], at: frame.timestamp)
                    if movingAfter == nil, associator.active.first?.recentMovement(configuration) == .moving { movingAfter = frame.timestamp }
                }
                let tracklet = try XCTUnwrap(associator.allTracklets.first)
                XCTAssertEqual(associator.allTracklets.count, 1)
                XCTAssertGreaterThan(try XCTUnwrap(tracklet.activity.lifetimeSpread), 0.12, "\(speed) m/s, \(fps) fps")
                XCTAssertGreaterThan(try XCTUnwrap(tracklet.activity.recentSpread), 0.12, "\(speed) m/s, \(fps) fps")
                XCTAssertLessThan(try XCTUnwrap(movingAfter), 0.3, "\(speed) m/s, \(fps) fps")
            }
        }
        // A 300 px person with 4 px of jitter on every joint, for four seconds.
        let still = People.jittering(feet: Vector2(x: 900, y: 900), heightPixels: 300, noisePixels: 4, frameCount: 240, seed: 8)
        var associator = TrackletAssociator(configuration: configuration, retainsRetired: true)
        for index in 0..<240 {
            _ = associator.ingest([PoseFrame(index: index, timestamp: Double(index) / 60, joints: still(index) ?? [:])], at: Double(index) / 60)
        }
        let tracklet = try XCTUnwrap(associator.allTracklets.first)
        XCTAssertEqual(associator.allTracklets.count, 1)
        XCTAssertLessThan(try XCTUnwrap(tracklet.activity.lifetimeSpread), 0.045)
        XCTAssertLessThan(try XCTUnwrap(tracklet.activity.recentSpread), 0.045)
        XCTAssertEqual(tracklet.lifetimeMovement(configuration), .still)
        XCTAssertEqual(tracklet.recentMovement(configuration), .still)
    }
}
