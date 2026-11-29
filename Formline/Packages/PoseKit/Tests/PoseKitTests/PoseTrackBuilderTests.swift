import Core
import TestSupport
import XCTest
@testable import PoseKit

final class PoseTrackBuilderTests: XCTestCase {
    private func builder(pose: any PoseProvider = SyntheticPoseProvider(),
                         foot: any FootKeypointProvider = UnavailableFootKeypointProvider(),
                         flags: FeatureFlags = .defaults,
                         configuration: PoseTrackBuilder.Configuration = .init()) -> PoseTrackBuilder {
        PoseTrackBuilder(poseProvider: pose, footProvider: foot, flags: flags, configuration: configuration)
    }

    // MARK: Frames, fps, size, source

    /// Frame count, indices, timestamps, fps and image size all come through, at every frame rate; the output is
    /// RAW — exactly the detector's numbers, no smoothing.
    func testTreadmillClipComesThroughFrameForFrameAndUnsmoothed() async throws {
        for fps in [60.0, 120, 240] {
            let run = try Runs.treadmill(fps: fps, seconds: 2, noise: 2.5)
            let track = try await builder().buildTrack(from: SyntheticFrameSource(run: run))
            XCTAssertEqual(track.frames.count, run.track.frames.count, "\(fps) fps")
            XCTAssertEqual(track.frames.count, Int(2 * fps))
            XCTAssertEqual(track.frames, run.track.frames.map(\.bodyOnly), "raw keypoints, untouched")
            XCTAssertEqual(track.nominalFPS, fps)
            XCTAssertEqual(track.fpsTier, FPSTier(fps: fps))
            XCTAssertEqual(track.imageSize, run.config.imageSize)
            XCTAssertEqual(track.source, .synthetic)
            XCTAssertFalse(track.hasFootKeypoints)
        }
    }

    func testImageSizeAndFrameRateComeFromTheSourceDescription() async throws {
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = 59.94
        config.durationSeconds = 1
        config.imageSize = PixelSize(width: 1080, height: 1920)
        let run = try SyntheticRunner(config: config).generate()
        let track = try await builder().buildTrack(from: SyntheticFrameSource(run: run))
        XCTAssertEqual(track.nominalFPS, 59.94)
        XCTAssertEqual(track.imageSize, PixelSize(width: 1080, height: 1920))
        XCTAssertEqual(track.fpsTier, .fps60)
    }

    /// Frames with no runner (outdoors between passes; detector dropouts) are omitted, and the frames that remain
    /// keep the video's own frame indices.
    func testFramesWithoutTheRunnerAreOmitted() async throws {
        let run = try Runs.outdoor()
        let source = SyntheticFrameSource(run: run)
        let provider = SyntheticPoseProvider(noPersonFrameIndices: Set(run.track.frames[40..<45].map(\.index)))
        let track = try await builder(pose: provider).buildTrack(from: source)
        let expected = run.track.frames.map(\.bodyOnly).filter { !provider.noPersonFrameIndices.contains($0.index) && RunnerTracker.isPerson($0) }
        XCTAssertEqual(track.frames, expected)
        XCTAssertLessThan(track.frames.count, run.config.frameCount)
        XCTAssertGreaterThan(track.frames.count, 300)
        XCTAssertEqual(track.frames.map(\.index), track.frames.map(\.index).sorted())
        XCTAssertNotEqual(track.frames.first?.index, 0, "the clip starts with an empty lead-in")
    }

    func testClipWithNobodyGivesAnEmptyTrackNotAnError() async throws {
        let empty = PoseTrack(frames: [], nominalFPS: 120, imageSize: PixelSize(width: 1920, height: 1080), hasFootKeypoints: false, source: .synthetic)
        let track = try await builder().buildTrack(from: SyntheticFrameSource(track: empty, totalFrameCount: 60))
        XCTAssertEqual(track.frames, [])
        XCTAssertEqual(track.nominalFPS, 120)
        XCTAssertFalse(track.hasFootKeypoints)
    }

    /// The runner is picked, not the bystander — through the whole builder, with the synthetic detector's bystander.
    func testBystanderInTheClipIsNotTracked() async throws {
        let run = try Runs.outdoor()
        for listedFirst in [false, true] {
            let bystander = SyntheticBystander.standing(feet: Vector2(x: 1500, y: 1000), heightPixels: 560, listedFirst: listedFirst)
            let track = try await builder(pose: SyntheticPoseProvider(bystander: bystander)).buildTrack(from: SyntheticFrameSource(run: run))
            XCTAssertEqual(track.frames, run.track.frames.map(\.bodyOnly).filter { RunnerTracker.isPerson($0) }, "listedFirst \(listedFirst)")
        }
    }

    func testSourceIsInferredOrTakenFromTheConfiguration() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 0.5)
        let source = SyntheticFrameSource(run: run)
        let inferred = try await builder().buildTrack(from: source)
        XCTAssertEqual(inferred.source, .synthetic)
        let fixture = try await builder(configuration: .init(source: .fixture)).buildTrack(from: source)
        XCTAssertEqual(fixture.source, .fixture)

        // A frame that carries an image (here: any object standing in for a pixel buffer) marks the clip as camera footage.
        let size = PixelSize(width: 640, height: 480)
        let imageFrames = (0..<3).map { VideoFrame(index: $0, timestamp: Double($0) / 30, size: size, payload: .image(PlatformImage(NSObject()))) }
        let description = FrameSourceDescription(nominalFPS: 30, size: size, durationSeconds: 0.1, isLive: false)
        let vision = try await builder().buildTrack(from: ArrayFrameSource(frames: imageFrames, description: description))
        XCTAssertEqual(vision.source, .vision)
        XCTAssertEqual(vision.frames, [], "the synthetic detector finds nobody in an image")
    }

    /// Timestamps always ascend: a frame that does not move forward in time is skipped.
    func testFramesThatDoNotMoveForwardInTimeAreSkipped() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        var poses = run.track.frames
        let duplicate = PoseFrame(index: 999, timestamp: poses[20].timestamp, joints: poses[21].joints)
        poses.insert(duplicate, at: 21)
        let provider = ScriptedPoseProvider()
        let track = try await builder(pose: provider).buildTrack(from: ArrayFrameSource(poses: poses, nominalFPS: 60))
        XCTAssertEqual(track.frames, run.track.frames.map(\.bodyOnly))
        XCTAssertEqual(provider.calls.count, 60, "the stale frame is not even sent to the detector")
    }

    // MARK: Foot keypoints: flag × availability

    /// Spec §4.1: heel/toe keypoints are used only when flag `footPose` is on AND the provider reports available.
    func testFootKeypointsAreMergedOnlyWhenTheFlagIsOnAndTheProviderIsAvailable() async throws {
        let run = try Runs.treadmill(fps: 120, seconds: 1)
        XCTAssertTrue(run.track.hasFootKeypoints, "the synthetic clip carries heel and toe keypoints")
        for flagOn in [true, false] {
            for available in [true, false] {
                let foot = SyntheticFootKeypointProvider(isAvailable: available)
                let flags = FeatureFlags(overrides: [.footPose: flagOn])
                let subject = builder(foot: foot, flags: flags)
                let track = try await subject.buildTrack(from: SyntheticFrameSource(run: run))
                let label = "flag \(flagOn), available \(available)"
                let expectMerged = flagOn && available
                XCTAssertEqual(subject.usesFootKeypoints, expectMerged, label)
                XCTAssertEqual(track.hasFootKeypoints, expectMerged, label)
                XCTAssertEqual(track.frames.count, run.track.frames.count, label)
                if expectMerged {
                    XCTAssertEqual(track.frames, run.track.frames, label + ": body and foot joints exactly as detected")
                    XCTAssertTrue(track.frames.allSatisfy { $0.footJoints.count == 6 }, label)
                } else {
                    XCTAssertEqual(track.frames, run.track.frames.map(\.bodyOnly), label)
                    XCTAssertTrue(track.frames.allSatisfy { $0.footJoints.isEmpty }, label)
                }
            }
        }
    }

    func testFlagDefaultIsOnButTheMVPProviderIsNeverAvailable() async throws {
        XCTAssertTrue(FeatureFlags.defaults.isEnabled(.footPose))
        let run = try Runs.treadmill(fps: 60, seconds: 0.5)
        let subject = builder(foot: UnavailableFootKeypointProvider(), flags: .defaults)
        XCTAssertFalse(subject.usesFootKeypoints)
        let track = try await subject.buildTrack(from: SyntheticFrameSource(run: run))
        XCTAssertFalse(track.hasFootKeypoints)
        XCTAssertTrue(track.frames.allSatisfy { $0.footJoints.isEmpty })
    }

    /// The foot provider is not even asked unless its keypoints will be used.
    func testFootProviderIsOnlyAskedWhenItsKeypointsWillBeUsed() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 0.5)
        let heel = Keypoint(x: 1, y: 2, confidence: 0.9)
        for (flagOn, available, expectedCalls) in [(true, true, run.track.frames.count), (false, true, 0), (true, false, 0), (false, false, 0)] {
            let foot = CountingFootProvider(isAvailable: available, answer: [.leftHeel: heel])
            _ = try await builder(foot: foot, flags: FeatureFlags(overrides: [.footPose: flagOn])).buildTrack(from: SyntheticFrameSource(run: run))
            XCTAssertEqual(foot.calls.count, expectedCalls, "flag \(flagOn), available \(available)")
        }
    }

    /// Heel/toe joints can only come from the foot provider: any the body detector passes along are dropped, and
    /// anything the foot provider returns that is not a usable foot joint is dropped too.
    func testOnlyUsableFootJointsFromTheFootProviderGetIn() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 0.5)
        let source = SyntheticFrameSource(run: run)
        let leaky = SyntheticPoseProvider(includesFootJoints: true)

        let off = try await builder(pose: leaky, flags: FeatureFlags(overrides: [.footPose: false])).buildTrack(from: source)
        XCTAssertFalse(off.hasFootKeypoints)
        XCTAssertEqual(off.frames, run.track.frames.map(\.bodyOnly))

        let heel = Keypoint(x: 10, y: 20, confidence: 0.8)
        let answer: [JointName: Keypoint] = [
            .leftHeel: heel,
            .nose: Keypoint(x: 0, y: 0, confidence: 1),                         // not a foot joint
            .rightHeel: Keypoint(x: .nan, y: 5, confidence: 0.9),               // not a number
            .leftBigToe: Keypoint(x: 5, y: .infinity, confidence: 0.9),
        ]
        let on = try await builder(pose: leaky, foot: CountingFootProvider(isAvailable: true, answer: answer)).buildTrack(from: source)
        XCTAssertTrue(on.hasFootKeypoints)
        for (frame, original) in zip(on.frames, run.track.frames) {
            XCTAssertEqual(frame.footJoints, [.leftHeel: heel])
            XCTAssertEqual(frame.bodyOnly, original.bodyOnly, "the body joints, the nose included, are the detector's")
        }
    }

    /// `hasFootKeypoints` says what is in the track, not what was hoped for: an available provider that finds
    /// nothing leaves it false.
    func testHasFootKeypointsIsFalseWhenAnAvailableProviderFindsNothing() async throws {
        var config = SyntheticRunnerConfig.treadmill(beltSpeed: 3.3)
        config.fps = 60
        config.durationSeconds = 0.5
        config.includeFootKeypoints = false
        let run = try SyntheticRunner(config: config).generate()
        let subject = builder(foot: SyntheticFootKeypointProvider(isAvailable: true))
        XCTAssertTrue(subject.usesFootKeypoints)
        let track = try await subject.buildTrack(from: SyntheticFrameSource(run: run))
        XCTAssertFalse(track.hasFootKeypoints)
        XCTAssertEqual(track.frames, run.track.frames)
    }

    func testPoseModelIdentifierNamesTheFootModelOnlyWhenItIsUsed() {
        let foot = SyntheticFootKeypointProvider(isAvailable: true)
        XCTAssertEqual(builder(foot: foot).poseModelIdentifier, "synthetic-body-2d+synthetic-footpose")
        XCTAssertEqual(builder(foot: foot, flags: FeatureFlags(overrides: [.footPose: false])).poseModelIdentifier, "synthetic-body-2d")
        XCTAssertEqual(builder(foot: SyntheticFootKeypointProvider(isAvailable: false)).poseModelIdentifier, "synthetic-body-2d")
        XCTAssertEqual(builder().poseModelIdentifier, "synthetic-body-2d")
    }
}
