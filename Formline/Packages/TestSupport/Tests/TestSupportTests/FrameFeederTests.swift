import Core
import XCTest
@testable import TestSupport

/// Frame sources and provider doubles (contract B4).
final class FrameFeederTests: XCTestCase {
    private func collect(_ source: any FrameSource) async throws -> [VideoFrame] {
        var frames: [VideoFrame] = []
        for try await frame in source.frames() { frames.append(frame) }
        return frames
    }

    private func pose(_ frame: VideoFrame) -> PoseFrame? {
        if case .syntheticPose(let pose) = frame.payload { return pose }
        return nil
    }

    private func imageFrame(index: Int = 0) -> VideoFrame {
        VideoFrame(index: index, timestamp: 0, size: PixelSize(width: 10, height: 10), payload: .image(PlatformImage(NSObject())))
    }

    // MARK: SyntheticFrameSource

    func testSyntheticFrameSourceReplaysTheRunOneFramePerVideoFrame() async throws {
        let config = Runs.short(.typical, seconds: 1, fps: 60)
        let run = try Runs.generate(config)
        let source = SyntheticFrameSource(run: run)
        let description = try await source.describe()
        XCTAssertEqual(description, FrameSourceDescription(nominalFPS: 60, size: config.imageSize, durationSeconds: 1, isLive: false))
        let frames = try await collect(source)
        XCTAssertEqual(frames.count, 60)
        XCTAssertEqual(frames.map(\.index), Array(0..<60))
        for (frame, expected) in zip(frames, run.track.frames) {
            XCTAssertEqual(frame.timestamp, expected.timestamp)
            XCTAssertEqual(frame.size, config.imageSize)
            XCTAssertEqual(pose(frame), expected)
        }
        // A source can be iterated more than once.
        let again = try await collect(source)
        XCTAssertEqual(again.count, 60)
    }

    func testSyntheticFrameSourceEmitsEmptyPosesWhereNobodyIsInView() async throws {
        var config = SyntheticRunnerConfig.outdoorOutAndBack
        config.fps = 30
        config.frameDropoutProbability = 0.1
        let run = try Runs.generate(config)
        let frames = try await collect(SyntheticFrameSource(run: run))
        XCTAssertEqual(frames.count, config.frameCount, "like a recorded movie: every frame of the clip")
        XCTAssertEqual(frames.map(\.index), Array(0..<config.frameCount))
        let delivered = Dictionary(uniqueKeysWithValues: run.track.frames.map { ($0.index, $0) })
        var empty = 0
        for frame in frames {
            let carried = try XCTUnwrap(pose(frame))
            XCTAssertEqual(frame.timestamp, Double(frame.index) / 30, accuracy: 1e-12)
            if let expected = delivered[frame.index] {
                XCTAssertEqual(carried, expected)
            } else {
                XCTAssertTrue(carried.joints.isEmpty)
                empty += 1
            }
        }
        XCTAssertEqual(empty, config.frameCount - run.track.frames.count)
        XCTAssertGreaterThan(empty, 40, "lead-in, gap and dropped frames")

        let compact = try await collect(SyntheticFrameSource(run: run, emitsEmptyFrames: false))
        XCTAssertEqual(compact.compactMap(pose), run.track.frames)
    }

    func testSyntheticFrameSourceFromAConfigurationOrABareTrack() async throws {
        let config = Runs.short(.typical, seconds: 0.5, fps: 60)
        let fromConfig = try SyntheticFrameSource(config: config)
        let run = try Runs.generate(config)
        let framesFromConfig = try await collect(fromConfig)
        XCTAssertEqual(framesFromConfig.compactMap(pose), run.track.frames)

        let bare = SyntheticFrameSource(track: run.track)
        let bareDescription = try await bare.describe()
        XCTAssertEqual(bareDescription.durationSeconds ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertFalse(bareDescription.isLive)
        XCTAssertThrowsError(try SyntheticFrameSource(config: { var bad = config; bad.view = .rear; return bad }()))
    }

    /// Real-time pacing delivers the same frames in the same order. The stream is built with a sleeper that
    /// returns at once, so the test does not wait (contract A.8: no sleeps); the pauses themselves are checked in
    /// `HardeningTests.testRealTimePacingWaitsTheTimestampGapDividedBySpeed`.
    func testRealTimePacingDeliversTheSameFramesInOrder() async throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.1, fps: 60))
        let source = SyntheticFrameSource(run: run, pacing: .realTime(speed: 1))
        XCTAssertEqual(source.pacing, .realTime(speed: 1))
        let paced = FrameStream.make(FrameStream.videoFrames(for: source.track, totalFrameCount: source.totalFrameCount),
                                     pacing: source.pacing, sleep: { _ in })
        var frames: [VideoFrame] = []
        for try await frame in paced { frames.append(frame) }
        XCTAssertEqual(frames.map(\.index), Array(0..<6))
        XCTAssertEqual(frames.compactMap(pose), run.track.frames)
    }

    // MARK: SyntheticPoseProvider

    func testPoseProviderReturnsTheCarriedPoseWithVisionJointsOnly() async throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.2, fps: 60))
        let frames = try await collect(SyntheticFrameSource(run: run))
        let provider = SyntheticPoseProvider()
        XCTAssertEqual(provider.modelIdentifier, "synthetic-body-2d")
        for (frame, expected) in zip(frames, run.track.frames) {
            let people = try await provider.poses(in: frame)
            XCTAssertEqual(people.count, 1)
            let person = try XCTUnwrap(people.first)
            XCTAssertEqual(person.index, frame.index)
            XCTAssertEqual(person.timestamp, frame.timestamp)
            XCTAssertEqual(Set(person.joints.keys), Set(JointName.visionJoints), "like Vision: 19 joints, no heel or toe")
            for joint in JointName.visionJoints { XCTAssertEqual(person[joint], expected[joint]) }
        }
        let withFeet = try await SyntheticPoseProvider(includesFootJoints: true).poses(in: frames[0])
        XCTAssertEqual(withFeet.first, run.track.frames[0])
    }

    func testPoseProviderFindsNobodyInImagesEmptyFramesAndConfiguredFrames() async throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.1, fps: 60))
        let frames = try await collect(SyntheticFrameSource(run: run))
        let provider = SyntheticPoseProvider(noPersonFrameIndices: [2, 3])
        let inImage = try await provider.poses(in: imageFrame())
        XCTAssertTrue(inImage.isEmpty, "an image payload carries no synthetic pose")
        let empty = VideoFrame(index: 9, timestamp: 0.15, size: run.track.imageSize, payload: .syntheticPose(PoseFrame(index: 9, timestamp: 0.15, joints: [:])))
        let inEmpty = try await provider.poses(in: empty)
        XCTAssertTrue(inEmpty.isEmpty, "an empty pose means nobody is in the picture")
        var counts: [Int] = []
        for frame in frames { counts.append(try await provider.poses(in: frame).count) }
        XCTAssertEqual(counts, [1, 1, 0, 0, 1, 1])
    }

    func testPoseProviderCanAddABystander() async throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.1, fps: 60))
        let frames = try await collect(SyntheticFrameSource(run: run))
        let bystander = SyntheticBystander.standing(feet: Vector2(x: 300, y: 900), heightPixels: 400, confidence: 0.6)
        XCTAssertEqual(bystander.joints.count, 19)
        XCTAssertEqual(try XCTUnwrap(bystander.joints[.rightAnkle]).y, 900 - 0.039 * 400, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(bystander.joints[.rightHip]).x, 300, accuracy: 1e-9)

        let behind = try await SyntheticPoseProvider(bystander: bystander).poses(in: frames[0])
        XCTAssertEqual(behind.count, 2)
        XCTAssertEqual(behind[1].joints, bystander.joints)
        XCTAssertEqual(behind[1].index, frames[0].index)
        var listedFirst = bystander
        listedFirst.listedFirst = true
        let inFront = try await SyntheticPoseProvider(bystander: listedFirst).poses(in: frames[0])
        XCTAssertEqual(inFront[0].joints, bystander.joints, "providers make no promise about order")
        // The bystander is still there when the runner is not, but never in an image frame.
        let alone = try await SyntheticPoseProvider(noPersonFrameIndices: [0], bystander: bystander).poses(in: frames[0])
        XCTAssertEqual(alone.count, 1)
        let image = try await SyntheticPoseProvider(bystander: bystander).poses(in: imageFrame())
        XCTAssertTrue(image.isEmpty)
    }

    // MARK: SyntheticFootKeypointProvider

    func testFootProviderServesTheCarriedFootJointsWhenAvailable() async throws {
        let run = try Runs.generate(Runs.short(.noisy, seconds: 0.2, fps: 60))
        let frames = try await collect(SyntheticFrameSource(run: run, emitsEmptyFrames: false))
        let body = SyntheticPoseProvider()
        let feet = SyntheticFootKeypointProvider()
        XCTAssertTrue(feet.isAvailable)
        XCTAssertEqual(feet.modelIdentifier, "synthetic-footpose")
        for (frame, expected) in zip(frames, run.track.frames) {
            let people = try await body.poses(in: frame)
            let person = try XCTUnwrap(people.first)
            let joints = try await feet.footKeypoints(in: frame, body: person)
            XCTAssertTrue(joints.keys.allSatisfy(\.isFootModelJoint), "only foot joints")
            XCTAssertEqual(joints, expected.joints.filter { $0.key.isFootModelJoint })
            XCTAssertGreaterThanOrEqual(joints.count, 4)
        }
    }

    func testFootProviderReturnsNothingWhenUnavailableOrForAnotherPersonOrWithoutFootData() async throws {
        let run = try Runs.generate(Runs.short(.typical, seconds: 0.1, fps: 60))
        let frames = try await collect(SyntheticFrameSource(run: run))
        let frame = try XCTUnwrap(frames.first)
        let people = try await SyntheticPoseProvider().poses(in: frame)
        let person = try XCTUnwrap(people.first)

        let unavailable = SyntheticFootKeypointProvider(isAvailable: false)
        XCTAssertFalse(unavailable.isAvailable)
        XCTAssertNil(unavailable.modelIdentifier, "no model file → no identifier")
        let none = try await unavailable.footKeypoints(in: frame, body: person)
        XCTAssertTrue(none.isEmpty)

        let available = SyntheticFootKeypointProvider()
        let bystander = PoseFrame(index: frame.index, timestamp: frame.timestamp,
                                  joints: SyntheticBystander.standing(feet: Vector2(x: 200, y: 900), heightPixels: 500).joints)
        let forBystander = try await available.footKeypoints(in: frame, body: bystander)
        XCTAssertTrue(forBystander.isEmpty, "a bystander has no synthetic feet")
        let forImage = try await available.footKeypoints(in: imageFrame(), body: person)
        XCTAssertTrue(forImage.isEmpty)

        var noFeet = Runs.short(.typical, seconds: 0.1, fps: 60)
        noFeet.includeFootKeypoints = false
        let bareFrames = try await collect(SyntheticFrameSource(config: noFeet))
        let bare = try XCTUnwrap(bareFrames.first)
        let barePeople = try await SyntheticPoseProvider().poses(in: bare)
        let barePerson = try XCTUnwrap(barePeople.first)
        let fromBare = try await available.footKeypoints(in: bare, body: barePerson)
        XCTAssertTrue(fromBare.isEmpty)
    }

    // MARK: Array and failing sources

    func testArrayFrameSourceFeedsAnyPoses() async throws {
        let poses = (0..<5).map { PoseFrame(index: $0 * 2, timestamp: Double($0) * 0.1, joints: [.nose: Keypoint(x: Double($0), y: 1, confidence: 0.5)]) }
        let source = ArrayFrameSource(poses: poses, nominalFPS: 10, size: PixelSize(width: 640, height: 480))
        let description = try await source.describe()
        XCTAssertEqual(description, FrameSourceDescription(nominalFPS: 10, size: PixelSize(width: 640, height: 480), durationSeconds: 0.5, isLive: false))
        let frames = try await collect(source)
        XCTAssertEqual(frames.map(\.index), [0, 2, 4, 6, 8])
        XCTAssertEqual(frames.compactMap(pose), poses)
        let live = ArrayFrameSource(poses: poses, nominalFPS: 10, isLive: true)
        let liveDescription = try await live.describe()
        XCTAssertNil(liveDescription.durationSeconds, "a live source has no duration")
        let empty = try await collect(ArrayFrameSource(poses: [], nominalFPS: 30))
        XCTAssertTrue(empty.isEmpty)
    }

    func testFailingFrameSourceThrowsAfterTheRequestedNumberOfFrames() async throws {
        struct Boom: Error, Equatable {}
        let poses = (0..<10).map { PoseFrame(index: $0, timestamp: Double($0) / 30, joints: [:]) }
        for failAfter in [0, 3, 10, 25] {
            let source = FailingFrameSource(poses: poses, nominalFPS: 30, failAfter: failAfter)
            var received = 0
            do {
                for try await _ in source.frames() { received += 1 }
                XCTFail("the stream must throw")
            } catch let failure as FailingFrameSource.Failure {
                XCTAssertEqual(failure.framesDelivered, min(failAfter, 10))
            }
            XCTAssertEqual(received, min(failAfter, 10))
        }
        let custom = FailingFrameSource(poses: poses, failAfter: 2, error: Boom())
        do {
            for try await _ in custom.frames() {}
            XCTFail("the stream must throw")
        } catch {
            XCTAssertTrue(error is Boom)
        }
        let described = try await custom.describe()
        XCTAssertEqual(described.nominalFPS, 240)
        let broken = FailingFrameSource(failAfter: 0, error: Boom(), failsOnDescribe: true)
        do {
            _ = try await broken.describe()
            XCTFail("describe must throw")
        } catch {
            XCTAssertTrue(error is Boom)
        }
    }
}
