import Core
import XCTest
@testable import TestSupport

/// Edge cases found in review: undelivered passes, meaningless configurations that used to slip through or be
/// reported as kinematics, numeric conversions that could trap, and real-time pacing without real sleeping.
final class HardeningTests: XCTestCase {
    // MARK: Ground truth never points at frames that are not in the track

    /// `GaitEvent.frameIndex` and `RunPass` indices are "positions in `SyntheticRun.track.frames`": when the
    /// detector drops EVERY frame there is no track, so there can be no events and no passes.
    func testTruthHasNoEventsOrPassesWhenEveryFrameIsDropped() throws {
        for environment in CaptureEnvironment.allCases {
            var config = SyntheticRunnerConfig.typical
            config.environment = environment
            config.durationSeconds = environment == .treadmill ? 2 : 8
            config.fps = 60
            config.frameDropoutProbability = 1
            let run = try SyntheticRunner(config: config).generate()
            XCTAssertTrue(run.track.frames.isEmpty)
            XCTAssertFalse(run.cleanTrack.frames.isEmpty, "the runner was there; the detector saw nothing")
            XCTAssertTrue(run.truth.events.isEmpty, "\(environment): an event needs a frame to point at")
            XCTAssertTrue(run.truth.passes.isEmpty)
            XCTAssertNil(run.truth.values[.cadence])
            XCTAssertNil(run.truth.values[.footLandingDistance])
        }
    }

    /// With heavy frame dropout every truth index is still a valid position, in the right pass, and the nearest
    /// DELIVERED frame of that pass (brute force over the pass).
    func testTruthIndicesStayValidAndNearestUnderHeavyFrameDropout() throws {
        let clips: [(environment: CaptureEnvironment, seconds: Double)] = [(.treadmill, 4), (.outdoor, 8)]
        for (environment, seconds) in clips {
            var config = SyntheticRunnerConfig.typical
            config.environment = environment
            config.durationSeconds = seconds
            config.fps = 120
            config.frameDropoutProbability = 0.6
            config.seed = 77
            let run = try SyntheticRunner(config: config).generate()
            let frames = run.track.frames
            XCTAssertLessThan(Double(frames.count), 0.5 * Double(run.cleanTrack.frames.count))
            XCTAssertFalse(run.truth.events.isEmpty)
            var previousLast = -1
            for pass in run.truth.passes {
                XCTAssertEqual(pass.firstFrameIndex, previousLast + 1, "passes tile the delivered track")
                XCTAssertTrue(frames.indices.contains(pass.lastFrameIndex))
                previousLast = pass.lastFrameIndex
            }
            XCTAssertEqual(previousLast, frames.count - 1)
            for event in run.truth.events {
                let pass = try XCTUnwrap(run.truth.passes.first { $0.contains(frameIndex: event.frameIndex) }, "\(environment): event outside every pass")
                let nearest = try XCTUnwrap((pass.firstFrameIndex...pass.lastFrameIndex).min { abs(frames[$0].timestamp - event.time) < abs(frames[$1].timestamp - event.time) })
                XCTAssertEqual(abs(frames[event.frameIndex].timestamp - event.time), abs(frames[nearest].timestamp - event.time), accuracy: 1e-12)
            }
            XCTAssertEqual(run.truth.events.map(\.time), run.truth.events.map(\.time).sorted(), "events are in time order")
        }
    }

    // MARK: Meaningless configurations are `invalidConfiguration`, not kinematics and not a silent odd clip

    func testConfigurationsWithNoMeaningAreRejectedAsInvalid() {
        let mutations: [(String, (inout SyntheticRunnerConfig) -> Void)] = [
            ("a foot with a negative contact time", { $0.contactTimeMs = 100; $0.contactTimeAsymmetryMs = 400 }),
            ("a foot with zero contact time", { $0.contactTimeMs = 100; $0.contactTimeAsymmetryMs = -200 }),
            ("a foot with 30 ms of contact", { $0.contactTimeMs = 200; $0.contactTimeAsymmetryMs = 340 }),
            ("a trunk that swings through 500°", { $0.trunkLeanOscillationDegrees = 500 }),
            ("arms that windmill", { $0.armSwingDegrees = 5000 }),
            ("an elbow range beyond a half turn", { $0.elbowAngleRangeDegrees = 181 }),
            ("a runner a million pixels tall", { $0.pixelsPerMeter = 1e6 }),
            ("a runner smaller than a pixel", { $0.pixelsPerMeter = 1e-6 }),
            ("outdoor passes with no gap between them", { $0.environment = .outdoor; $0.passCount = 2; $0.gapSeconds = 0 }),
            ("outdoor passes one frame apart", { $0.environment = .outdoor; $0.passCount = 3; $0.fps = 60; $0.gapSeconds = 0.02 }),
        ]
        for (name, mutate) in mutations {
            var config = SyntheticRunnerConfig()
            mutate(&config)
            XCTAssertThrowsError(try SyntheticRunner(config: config).generate(), name) { error in
                guard case SyntheticRunnerError.invalidConfiguration(let reason) = error else { return XCTFail("\(name): \(error)") }
                XCTAssertFalse(reason.isEmpty)
            }
        }
        // The limits themselves are still accepted.
        let accepted: [(inout SyntheticRunnerConfig) -> Void] = [
            { $0.trunkLeanOscillationDegrees = 30 }, { $0.armSwingDegrees = 180 }, { $0.elbowAngleRangeDegrees = 180 },
            { $0.contactTimeMs = 240; $0.contactTimeAsymmetryMs = 20 },
            { $0.environment = .outdoor; $0.passCount = 1; $0.gapSeconds = 0 },
            { $0.environment = .treadmill; $0.passCount = 5; $0.gapSeconds = 0 },
        ]
        for mutate in accepted {
            var config = SyntheticRunnerConfig()
            config.durationSeconds = 0.5
            mutate(&config)
            XCTAssertNoThrow(try SyntheticRunner(config: config).generate())
        }
    }

    /// `typical(speed:)` documents the speeds it can generate and how it fails outside them.
    func testTypicalForASpeedGeneratesFromOneToElevenMetresPerSecondAndFailsAsDocumentedOutside() {
        for tenth in stride(from: 10, through: 113, by: 1) {
            var config = SyntheticRunnerConfig.typical(speed: Double(tenth) / 10)
            config.durationSeconds = 0.25
            XCTAssertNoThrow(try SyntheticRunner(config: config).generate(), "\(Double(tenth) / 10) m/s")
        }
        XCTAssertThrowsError(try SyntheticRunner(config: .typical(speed: 0.7)).generate()) { error in
            guard case SyntheticRunnerError.infeasibleKinematics = error else { return XCTFail("0.7 m/s: \(error)") }
        }
        for speed in [11.4, 12] {
            XCTAssertThrowsError(try SyntheticRunner(config: .typical(speed: speed)).generate()) { error in
                guard case SyntheticRunnerError.invalidConfiguration = error else { return XCTFail("\(speed) m/s: \(error)") }
            }
        }
        XCTAssertThrowsError(try SyntheticRunner(config: .typical(speed: 0.49)).generate()) { error in
            guard case SyntheticRunnerError.invalidConfiguration = error else { return XCTFail("0.49 m/s: \(error)") }
        }
    }

    /// Contract B3: outdoor passes are "separated by gaps with no detection" — with the smallest gap the
    /// configuration accepts, the track still shows a break in the frame indices exactly where truth says a
    /// pass ends, and the runner comes back from the side truth says.
    func testOutdoorPassesAreAlwaysSeparatedByFramesWithNobodyInView() throws {
        for fps in [60.0, 240] {
            var config = SyntheticRunnerConfig.outdoorOutAndBack
            config.fps = fps
            config.passCount = 3
            config.gapSeconds = 2 / fps
            config.durationSeconds = 10
            let run = try SyntheticRunner(config: config).generate()
            XCTAssertEqual(run.truth.passes.count, 3)
            let frames = run.track.frames
            var breaks: [Int] = []
            for index in frames.indices.dropFirst() where frames[index].index - frames[index - 1].index > 1 { breaks.append(index) }
            XCTAssertEqual(breaks, run.truth.passes.dropFirst().map(\.firstFrameIndex), "\(fps) fps: a pass starts exactly where frames are missing")
            for pass in run.truth.passes {
                let first = try XCTUnwrap(frames[pass.firstFrameIndex].position(.root)), last = try XCTUnwrap(frames[pass.lastFrameIndex].position(.root))
                XCTAssertGreaterThan((last.x - first.x) * pass.direction.sign, 0.9 * config.imageSize.width, "the runner crosses the whole frame in the pass direction")
            }
        }
    }

    // MARK: Numeric conversions cannot trap

    func testFrameCountIsSafeForAnyDurationAndFrameRate() {
        var config = SyntheticRunnerConfig()
        XCTAssertEqual(config.frameCount, 2400)
        let cases: [(duration: Double, fps: Double, expected: Int)] = [
            (.nan, 240, 0), (.infinity, 240, 0), (-3, 240, 0), (10, .nan, 0), (10, -60, 0), (0, 240, 0),
            (1e200, 1e10, SyntheticRunnerConfig.maximumFrameCount), (1e300, 1e300, 0), (600, 1000, 600_000), (0.5, 60, 30),
        ]
        for (duration, fps, expected) in cases {
            config.durationSeconds = duration
            config.fps = fps
            XCTAssertEqual(config.frameCount, expected, "duration \(duration), fps \(fps)")
        }
        XCTAssertEqual(FrameStream.frameCount(durationSeconds: .nan, fps: 60), 0)
        XCTAssertEqual(FrameStream.frameCount(durationSeconds: 1e30, fps: 60), FrameStream.maximumFrameCount)
        XCTAssertEqual(FrameStream.frameCount(durationSeconds: 2, fps: 60), 120)
    }

    /// A damaged clip file may claim any duration or frame index; replaying it must neither trap nor ask for an
    /// unbounded number of padding frames.
    func testReplayingAClipWithAbsurdMetadataIsBounded() async throws {
        let pose = PoseFrame(index: 2, timestamp: 2.0 / 60, joints: [.nose: Keypoint(x: 1, y: 2, confidence: 0.5)])
        let track = PoseTrack(frames: [pose], nominalFPS: 60, imageSize: PixelSize(width: 64, height: 64), hasFootKeypoints: false, source: .fixture)
        let absurdDurations: [Double] = [.infinity, .nan, -5, 1e300]
        for duration in absurdDurations {
            let capture = Samples.captureMetadata(fps: 60, durationSeconds: duration)
            let source = SyntheticClipFrameSource(clip: SyntheticClipFile(track: track, capture: capture))
            XCTAssertLessThanOrEqual(source.totalFrameCount, FrameStream.maximumFrameCount, "duration \(duration)")
            XCTAssertGreaterThanOrEqual(source.totalFrameCount, 3, "the recorded frames are always counted")
        }
        let short = SyntheticClipFrameSource(clip: SyntheticClipFile(track: track, capture: Samples.captureMetadata(fps: 60, durationSeconds: 0.1)))
        XCTAssertEqual(short.totalFrameCount, 6)
        var indices: [Int] = []
        for try await frame in short.frames() { indices.append(frame.index) }
        XCTAssertEqual(indices, [0, 1, 2, 3, 4, 5])

        // A frame with an absurd index is still delivered, without padding up to it.
        let far = PoseFrame(index: Int.max, timestamp: 1, joints: pose.joints)
        let wild = PoseTrack(frames: [pose, far], nominalFPS: 60, imageSize: track.imageSize, hasFootKeypoints: false, source: .fixture)
        let wildSource = SyntheticClipFrameSource(clip: SyntheticClipFile(track: wild))
        XCTAssertEqual(wildSource.totalFrameCount, FrameStream.maximumFrameCount)
        let frames = FrameStream.videoFrames(for: wild, totalFrameCount: 10)
        XCTAssertEqual(frames.map(\.index), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, Int.max])
        XCTAssertEqual(FrameStream.videoFrames(for: wild, totalFrameCount: nil).map(\.index), [2, Int.max])
        // A track without a usable frame rate cannot be padded: only its own frames come out.
        let noRate = PoseTrack(frames: [pose], nominalFPS: .nan, imageSize: track.imageSize, hasFootKeypoints: false, source: .fixture)
        XCTAssertEqual(FrameStream.videoFrames(for: noRate, totalFrameCount: 10).map(\.index), [2])
    }

    func testRoundingAClipWithAnyDecimalCountKeepsFiniteCoordinates() throws {
        let track = PoseTrack(frames: [PoseFrame(index: 0, timestamp: 0, joints: [.nose: Keypoint(x: 123.456789, y: 0.000123456, confidence: 0.98765)])],
                              nominalFPS: 60, imageSize: PixelSize(width: 640, height: 480), hasFootKeypoints: false, source: .synthetic)
        let clip = SyntheticClipFile(track: track)
        for decimals in [-5, 0, 1, 12, 13, 400, Int.max] {
            let nose = try XCTUnwrap(clip.rounded(coordinateDecimals: decimals, confidenceDecimals: decimals).track.frames[0][.nose])
            XCTAssertTrue(nose.x.isFinite && nose.y.isFinite && nose.confidence.isFinite, "\(decimals) decimals")
            XCTAssertEqual(nose.x, 123.456789, accuracy: decimals <= 0 ? 0.5 : 0.05)
        }
        let one = try XCTUnwrap(clip.rounded(coordinateDecimals: 1, confidenceDecimals: 2).track.frames[0][.nose])
        XCTAssertEqual(one, Keypoint(x: 123.5, y: 0, confidence: 0.99))
        XCTAssertEqual(clip.rounded(coordinateDecimals: 400, confidenceDecimals: 400), clip.rounded(coordinateDecimals: 12, confidenceDecimals: 12))
    }

    func testSampleHelpersTolerateNonFiniteInput() {
        XCTAssertEqual(Samples.gaitEvent(time: .nan).frameIndex, 0)
        XCTAssertEqual(Samples.gaitEvent(time: .infinity).frameIndex, 0)
        XCTAssertEqual(Samples.gaitEvent(time: 1e300, fps: 1e300).frameIndex, 0)
        XCTAssertEqual(Samples.gaitEvent(time: 0.5, fps: 240).frameIndex, 120)
        let band = ValueInterval(lower: 10, upper: 20)
        let notNumbers: [Double] = [.nan, .infinity, -.infinity]
        for value in notNumbers {
            let judged = Samples.bandStatus(value: value, in: band)
            XCTAssertEqual(judged.status, .notMeasured, "a value that is not a number cannot be judged")
            XCTAssertEqual(judged.distanceOutside, 0)
        }
        XCTAssertEqual(Samples.bandStatus(value: 22.5, in: band).status, .watch)
    }

    // MARK: Real-time pacing, without sleeping

    /// Records the pauses real-time pacing asks for instead of taking them.
    /// `@unchecked Sendable`: `waits` is only touched while holding `lock`.
    private final class SleepRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var waits: [UInt64] = []

        func record(_ nanoseconds: UInt64) {
            lock.lock()
            waits.append(nanoseconds)
            lock.unlock()
        }

        var recorded: [UInt64] {
            lock.lock()
            defer { lock.unlock() }
            return waits
        }
    }

    private func videoFrames(timestamps: [Double]) -> [VideoFrame] {
        timestamps.enumerated().map { index, time in
            VideoFrame(index: index, timestamp: time, size: PixelSize(width: 8, height: 8),
                       payload: .syntheticPose(PoseFrame(index: index, timestamp: time, joints: [:])))
        }
    }

    /// "Frames arrive at their timestamps divided by `speed`": the pause before each frame is the timestamp gap
    /// over the speed, nothing before the first frame, and every frame arrives in order.
    func testRealTimePacingWaitsTheTimestampGapDividedBySpeed() async throws {
        let frames = videoFrames(timestamps: [0.5, 0.75, 0.75, 1.75, 1.5])
        let cases: [(speed: Double, pauses: [UInt64])] = [
            (1, [250_000_000, 1_000_000_000]), (4, [62_500_000, 250_000_000]), (0, [250_000_000, 1_000_000_000]), (.nan, [250_000_000, 1_000_000_000]),
        ]
        for (speed, expected) in cases {
            let recorder = SleepRecorder()
            var delivered: [Int] = []
            for try await frame in FrameStream.make(frames, pacing: .realTime(speed: speed), sleep: { recorder.record($0) }) {
                delivered.append(frame.index)
            }
            XCTAssertEqual(delivered, [0, 1, 2, 3, 4], "speed \(speed)")
            XCTAssertEqual(recorder.recorded, expected, "speed \(speed): no pause for equal or decreasing timestamps")
        }
    }

    func testRealTimeWaitsAreFiniteAndBounded() {
        XCTAssertEqual(FrameStream.waitNanoseconds(from: 0, to: 0.004, rate: 1), 4_000_000)
        XCTAssertEqual(FrameStream.waitNanoseconds(from: 1, to: 0.5, rate: 1), 0)
        XCTAssertEqual(FrameStream.waitNanoseconds(from: 0, to: .infinity, rate: 1), 0)
        XCTAssertEqual(FrameStream.waitNanoseconds(from: .nan, to: 1, rate: 1), 0)
        XCTAssertEqual(FrameStream.waitNanoseconds(from: 0, to: 1e12, rate: 1), UInt64(FrameStream.maximumWaitSeconds * 1_000_000_000))
    }

    /// A failing sleeper (a cancelled task) ends the stream quietly; a failure passed to the stream is thrown
    /// after the last frame.
    func testRealTimeStreamEndsWhenSleepingFailsAndThrowsItsFailureAtTheEnd() async throws {
        struct Cancelled: Error {}
        let frames = videoFrames(timestamps: [0, 0.1, 0.2])
        var delivered: [Int] = []
        for try await frame in FrameStream.make(frames, pacing: .realTime(speed: 1), sleep: { _ in throw Cancelled() }) {
            delivered.append(frame.index)
        }
        XCTAssertEqual(delivered, [0], "the first frame needs no pause; the stream stops at the first failed pause")

        delivered = []
        do {
            for try await frame in FrameStream.make(frames, pacing: .realTime(speed: 1), failure: FailingFrameSource.Failure(framesDelivered: 3), sleep: { _ in }) {
                delivered.append(frame.index)
            }
            XCTFail("the stream must throw its failure")
        } catch {
            XCTAssertEqual(error as? FailingFrameSource.Failure, FailingFrameSource.Failure(framesDelivered: 3))
        }
        XCTAssertEqual(delivered, [0, 1, 2])
    }
}
