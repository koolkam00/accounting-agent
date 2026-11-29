import Core
import TestSupport
import XCTest
@testable import PoseKit

/// The error a build ends with, or `nil` when it succeeds.
private func error(from work: () async throws -> PoseTrack) async -> (any Error)? {
    do {
        _ = try await work()
        return nil
    } catch {
        return error
    }
}

/// Cancellation, error propagation and progress reporting of `PoseTrackBuilder.buildTrack`.
final class PoseTrackBuilderFlowTests: XCTestCase {
    private func builder(pose: any PoseProvider = SyntheticPoseProvider(),
                         foot: any FootKeypointProvider = UnavailableFootKeypointProvider(),
                         configuration: PoseTrackBuilder.Configuration = .init()) -> PoseTrackBuilder {
        PoseTrackBuilder(poseProvider: pose, footProvider: foot, flags: .defaults, configuration: configuration)
    }


    // MARK: Cancellation

    /// "honours task cancellation promptly": cancelled while frame 30 is being processed, the build stops before
    /// the next frame and throws `CancellationError` — it never returns a truncated track.
    func testCancellationStopsBeforeTheNextFrame() async throws {
        let run = try Runs.treadmill(fps: 120, seconds: 3)
        let provider = ScriptedPoseProvider(cancelAtFrameIndex: 30)
        let recorder = ProgressRecorder()
        let subject = builder(pose: provider)
        // A task of its own, so that cancelling it cannot disturb the test's task.
        let outcome = await Task {
            await error(from: { try await subject.buildTrack(from: SyntheticFrameSource(run: run)) { recorder.record($0) } })
        }.value
        XCTAssertTrue(outcome is CancellationError, "\(String(describing: outcome))")
        XCTAssertEqual(provider.calls.count, 31, "frames 0…30 were looked at, frame 31 never was")
        XCTAssertNotEqual(recorder.values.last, 1, "a cancelled build must not report completion")
        XCTAssertLessThan(try XCTUnwrap(recorder.values.max()), 0.2)
    }

    /// Cancelled during the very last frame: the stream then simply ends, which must not pass for a finished clip.
    func testCancellationDuringTheLastFrameStillThrows() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        let lastIndex = try XCTUnwrap(run.track.frames.last?.index)
        let provider = ScriptedPoseProvider(cancelAtFrameIndex: lastIndex)
        let subject = builder(pose: provider)
        let outcome = await Task {
            await error(from: { try await subject.buildTrack(from: SyntheticFrameSource(run: run)) })
        }.value
        XCTAssertTrue(outcome is CancellationError, "\(String(describing: outcome))")
    }

    func testAnAlreadyCancelledTaskNeverTouchesTheDetector() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        let provider = ScriptedPoseProvider()
        let subject = builder(pose: provider)
        let outcome = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await error(from: { try await subject.buildTrack(from: SyntheticFrameSource(run: run)) })
        }.value
        XCTAssertTrue(outcome is CancellationError, "\(String(describing: outcome))")
        XCTAssertEqual(provider.calls.count, 0)
    }

    // MARK: Errors

    /// "propagates source errors": a clip that breaks off mid-way fails the build with the source's own error.
    func testSourceErrorMidClipIsPropagatedUnchanged() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 2)
        let recorder = ProgressRecorder()
        let failure = await error(from: {
            try await self.builder().buildTrack(from: FailingFrameSource(run: run, failAfter: 25)) { recorder.record($0) }
        })
        XCTAssertEqual(failure as? FailingFrameSource.Failure, FailingFrameSource.Failure(framesDelivered: 25))
        XCTAssertNotEqual(recorder.values.last, 1)

        let custom = await error(from: {
            try await self.builder().buildTrack(from: FailingFrameSource(run: run, failAfter: 0, error: TestFailure(label: "decoder")))
        })
        XCTAssertEqual(custom as? TestFailure, TestFailure(label: "decoder"))
    }

    func testSourceThatCannotDescribeItselfFailsBeforeAnyFrameIsRead() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        let provider = ScriptedPoseProvider()
        let recorder = ProgressRecorder()
        let source = FailingFrameSource(poses: run.track.frames, nominalFPS: 60, failAfter: 1000,
                                        error: TestFailure(label: "describe"), failsOnDescribe: true)
        let failure = await error(from: { try await self.builder(pose: provider).buildTrack(from: source) { recorder.record($0) } })
        XCTAssertEqual(failure as? TestFailure, TestFailure(label: "describe"))
        XCTAssertEqual(provider.calls.count, 0)
        XCTAssertEqual(recorder.values, [])
    }

    func testPoseProviderErrorIsPropagatedAndStopsTheBuild() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        let provider = ScriptedPoseProvider(throwAtFrameIndex: 12)
        let failure = await error(from: { try await self.builder(pose: provider).buildTrack(from: SyntheticFrameSource(run: run)) })
        XCTAssertEqual(failure as? TestFailure, TestFailure(label: "pose provider, frame 12"))
        XCTAssertEqual(provider.calls.count, 13)
    }

    func testFootProviderErrorIsPropagated() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        let failure = await error(from: {
            try await self.builder(foot: ThrowingFootProvider(throwAtFrameIndex: 7)).buildTrack(from: SyntheticFrameSource(run: run))
        })
        XCTAssertEqual(failure as? TestFailure, TestFailure(label: "foot provider, frame 7"))
    }

    // MARK: Progress

    /// "reports progress 0…1": starts at 0, ends at exactly 1, never goes backwards, never leaves 0…1, and does
    /// not flood the caller (a 720-frame clip produces about a hundred callbacks, not 720).
    func testProgressRunsFromZeroToOneWithoutEverDecreasing() async throws {
        for run in [try Runs.treadmill(fps: 240, seconds: 3), try Runs.outdoor()] {
            let recorder = ProgressRecorder()
            _ = try await builder().buildTrack(from: SyntheticFrameSource(run: run)) { recorder.record($0) }
            let values = recorder.values
            XCTAssertEqual(values.first, 0)
            XCTAssertEqual(values.last, 1)
            XCTAssertTrue(values.allSatisfy { $0 >= 0 && $0 <= 1 })
            XCTAssertTrue(zip(values, values.dropFirst()).allSatisfy { $0 < $1 }, "strictly increasing: \(values.prefix(8))…")
            XCTAssertGreaterThan(values.count, 50)
            XCTAssertLessThanOrEqual(values.count, 102)
            // Half-way through the frames, progress is about a half.
            XCTAssertTrue(values.contains { abs($0 - 0.5) < 0.02 })
        }
    }

    /// A source that does not know its length (live) cannot say how far along it is: 0, then 1 at the end.
    func testProgressForASourceOfUnknownLengthIsJustStartAndEnd() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 1)
        let recorder = ProgressRecorder()
        let source = ArrayFrameSource(poses: run.track.frames, nominalFPS: 60, isLive: true)
        let track = try await builder().buildTrack(from: source) { recorder.record($0) }
        XCTAssertEqual(track.frames.count, 60)
        XCTAssertEqual(recorder.values, [0, 1])
    }

    /// A source that delivers more frames than its duration promised never pushes progress past 1 or backwards.
    func testProgressStaysBelowOneUntilTheClipReallyEnds() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 2)
        let recorder = ProgressRecorder()
        let source = ArrayFrameSource(poses: run.track.frames, nominalFPS: 60, durationSeconds: 0.5)      // claims 30 frames, has 120
        _ = try await builder().buildTrack(from: source) { recorder.record($0) }
        let values = recorder.values
        XCTAssertEqual(values.last, 1)
        XCTAssertEqual(values.dropLast().max(), ProgressReporter.ceilingBeforeFinish)
        XCTAssertTrue(zip(values, values.dropFirst()).allSatisfy { $0 < $1 })
    }

    func testProgressStepIsConfigurable() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 2)
        let recorder = ProgressRecorder()
        var configuration = PoseTrackBuilder.Configuration()
        configuration.progressStep = 0.25
        _ = try await builder(configuration: configuration).buildTrack(from: SyntheticFrameSource(run: run)) { recorder.record($0) }
        XCTAssertEqual(recorder.values, [0, 0.25, 0.5, 0.75, 1])
    }

    func testBuildingWithoutAProgressHandlerWorks() async throws {
        let run = try Runs.treadmill(fps: 60, seconds: 0.5)
        let track = try await builder().buildTrack(from: SyntheticFrameSource(run: run))
        XCTAssertEqual(track.frames.count, 30)
    }
}
