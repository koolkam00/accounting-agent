import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// The simulated implementations of the ports: recorder, motion, speech, camera conditions.
final class SimulatedPortsTests: XCTestCase {
    private var scratch: TemporaryDirectory?

    override func setUpWithError() throws {
        scratch = try TemporaryDirectory()
    }

    override func tearDown() {
        scratch?.remove()
        scratch = nil
    }

    private func clipURL(_ name: String = "run") throws -> URL {
        try XCTUnwrap(scratch).file("\(name).\(PoseClipFile.fileExtension)")
    }

    private func syntheticRun(_ change: (inout SyntheticRunnerConfig) -> Void = { _ in }) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.typical
        config.fps = 120
        config.durationSeconds = 1
        change(&config)
        return try SyntheticRunner(config: config).generate()
    }

    // MARK: Clip file

    /// Task rule: "keep the format identical". A clip written here must be byte-for-byte what TestSupport's
    /// `SyntheticClipFile` writes for the same track and capture, and each must read the other's files.
    func testPoseClipFileIsByteIdenticalToTestSupportsFormat() throws {
        let run = try syntheticRun()
        XCTAssertEqual(PoseClipFile.fileExtension, SyntheticClipFile.fileExtension)
        XCTAssertEqual(PoseClipFile.currentFormatVersion, SyntheticClipFile.currentFormatVersion)
        XCTAssertEqual(try PoseClipFile(track: run.track).encoded(), try SyntheticClipFile(track: run.track).encoded())
        XCTAssertEqual(try PoseClipFile(track: run.track, capture: run.capture).encoded(),
                       try SyntheticClipFile(track: run.track, capture: run.capture).encoded())

        let fromHere = try SyntheticClipFile.decode(try PoseClipFile(track: run.track, capture: run.capture).encoded())
        XCTAssertEqual(fromHere.formatVersion, 1)
        XCTAssertEqual(fromHere.track, run.track)
        XCTAssertEqual(fromHere.capture, run.capture)
        // TestSupport's full file (with profile and ground truth) reads here too; the extra keys are ignored.
        let fromThere = try PoseClipFile.decode(try SyntheticClipFile(run: run).encoded())
        XCTAssertEqual(fromThere.track, run.track)
        XCTAssertEqual(fromThere.capture, run.capture)
        XCTAssertTrue(PoseClipFile.isClipFileName("Run-3.FormlineClip.json"))
        XCTAssertFalse(PoseClipFile.isClipFileName("run-3.json"))
    }

    // MARK: Recorder

    func testSyntheticClipRecorderWritesAClipThatReplays() async throws {
        let run = try syntheticRun()
        let url = try clipURL()
        let recorder = SyntheticClipRecorder()
        try await recorder.begin(ClipRecordingRequest(outputURL: url, nominalFPS: 120, size: run.track.imageSize))
        // The live picture has been running for a while: frame numbers and times do not start at zero.
        let offsetFrames = 600
        for pose in run.track.frames {
            let live = PoseFrame(index: pose.index + offsetFrames, timestamp: pose.timestamp + 5, joints: pose.joints)
            try await recorder.append(VideoFrame(index: live.index, timestamp: live.timestamp, size: run.track.imageSize, payload: .syntheticPose(live)))
        }
        let clip = try await recorder.finish()
        XCTAssertEqual(clip.url, url)
        XCTAssertEqual(clip.frameCount, 120)
        XCTAssertEqual(clip.durationSeconds, 1, accuracy: 1e-9)
        XCTAssertEqual(clip.droppedFrameCount, 0)
        let finished = await recorder.finishedClips
        XCTAssertEqual(finished, [clip])

        // TestSupport reads it back: same poses, renumbered from frame 0 and time 0.
        let file = try SyntheticClipFile.read(from: url)
        XCTAssertEqual(file.track.frames.count, run.track.frames.count)
        XCTAssertEqual(file.track.frames.map(\.index), run.track.frames.map(\.index))
        XCTAssertEqual(file.track.frames.first?.timestamp, 0)
        for (written, original) in zip(file.track.frames, run.track.frames) {
            XCTAssertEqual(written.timestamp, original.timestamp, accuracy: 1e-9)
            XCTAssertEqual(written.joints, original.joints)
        }
        XCTAssertEqual(file.track.nominalFPS, 120)
        XCTAssertEqual(file.track.imageSize, run.track.imageSize)
        XCTAssertEqual(file.track.source, .synthetic)
        XCTAssertTrue(file.track.hasFootKeypoints)

        var replayed = 0
        for try await frame in try SyntheticClipFrameSource(url: url).frames() {
            guard case .syntheticPose = frame.payload else { return XCTFail("a replayed clip carries poses") }
            replayed += 1
        }
        XCTAssertEqual(replayed, 120)
    }

    func testFramesWithNobodyInViewAreCountedButNotStored() async throws {
        let run = try syntheticRun { $0.includeFootKeypoints = false }
        let recorder = SyntheticClipRecorder()
        try await recorder.begin(ClipRecordingRequest(outputURL: try clipURL(), nominalFPS: 120, size: run.track.imageSize))
        for index in 0..<10 {
            let empty = PoseFrame(index: index, timestamp: Double(index) / 120, joints: [:])
            try await recorder.append(VideoFrame(index: index, timestamp: empty.timestamp, size: run.track.imageSize, payload: .syntheticPose(empty)))
        }
        let pose = run.track.frames[0]
        try await recorder.append(VideoFrame(index: 10, timestamp: 10.0 / 120, size: run.track.imageSize, payload: .syntheticPose(pose)))
        let clip = try await recorder.finish()
        XCTAssertEqual(clip.frameCount, 11)
        let track = try PoseClipFile.read(from: clip.url).track
        XCTAssertEqual(track.frames.map(\.index), [10])
        XCTAssertFalse(track.hasFootKeypoints)
    }

    func testRecorderErrors() async throws {
        let recorder = SyntheticClipRecorder()
        let request = ClipRecordingRequest(outputURL: try clipURL(), nominalFPS: 240, size: PixelSize(width: 1920, height: 1080))
        let frame = VideoFrame(index: 0, timestamp: 0, size: request.size, payload: .syntheticPose(TestFigure.standing(bodyHeight: 594)))
        await assertThrows(ClipRecorderError.notRecording) { try await recorder.append(frame) }
        await assertThrows(ClipRecorderError.notRecording) { _ = try await recorder.finish() }
        try await recorder.begin(request)
        await assertThrows(ClipRecorderError.alreadyRecording) { try await recorder.begin(request) }
        await assertThrows(ClipRecorderError.nothingRecorded) { _ = try await recorder.finish() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: request.outputURL.path), "nothing recorded, nothing written")
        let stillRecording = await recorder.isRecording
        XCTAssertFalse(stillRecording)

        // A folder that does not exist: the write fails and says so.
        let bad = ClipRecordingRequest(outputURL: try XCTUnwrap(scratch).url.appendingPathComponent("missing/run.formlineclip.json"),
                                       nominalFPS: 240, size: request.size)
        try await recorder.begin(bad)
        try await recorder.append(frame)
        do {
            _ = try await recorder.finish()
            XCTFail("writing into a missing folder must fail")
        } catch let error as ClipRecorderError {
            guard case .writingFailed = error else { return XCTFail("\(error)") }
        }
    }

    func testDiscardStopsAndLeavesNoFile() async throws {
        let recorder = SyntheticClipRecorder()
        let request = ClipRecordingRequest(outputURL: try clipURL("discarded"), nominalFPS: 240, size: PixelSize(width: 1920, height: 1080))
        try await recorder.begin(request)
        try await recorder.append(VideoFrame(index: 0, timestamp: 0, size: request.size, payload: .syntheticPose(TestFigure.standing(bodyHeight: 594))))
        await recorder.discard()
        let recording = await recorder.isRecording
        XCTAssertFalse(recording)
        XCTAssertFalse(FileManager.default.fileExists(atPath: request.outputURL.path))
        let discards = await recorder.discardCount
        XCTAssertEqual(discards, 1)
        await recorder.discard()      // safe at any time
        try await recorder.begin(request)      // and it can record again
    }

    // MARK: Motion

    func testFixedMotionSourceRepeatsItsReadingOnceStarted() async {
        let source = FixedMotionSource()
        let before = await source.currentSample()
        XCTAssertNil(before, "no reading before the sensor is started")
        await source.start(orientation: .portrait)
        for _ in 0..<3 {
            let sample = await source.currentSample()
            XCTAssertEqual(sample, .level())
        }
        let orientation = await source.orientation
        XCTAssertEqual(orientation, .portrait)
        await source.stop()
        let after = await source.currentSample()
        XCTAssertNil(after)
        let counts = await (source.startCount, source.stopCount)
        XCTAssertEqual(counts.0, 1)
        XCTAssertEqual(counts.1, 1)
    }

    func testFixedMotionSourceWalksThroughAScriptAndHoldsTheLastReading() async {
        let script = [MotionSample.level(), .held(rollDegrees: 4), .held(rollDegrees: 30)]
        let source = FixedMotionSource(script: script)
        await source.start(orientation: .landscapeRight)
        var seen: [MotionSample?] = []
        for _ in 0..<5 { seen.append(await source.currentSample()) }
        XCTAssertEqual(seen, [script[0], script[1], script[2], script[2], script[2]])
        var streamed: [MotionSample] = []
        for await sample in source.samples() { streamed.append(sample) }
        XCTAssertEqual(streamed, script)

        let none = FixedMotionSource(script: [])
        await none.start(orientation: .portrait)
        let sample = await none.currentSample()
        XCTAssertNil(sample, "an empty script is a device with no motion sensor")
    }

    // MARK: Speech and conditions

    func testSilentSpeechGuideRecordsWhatWouldBeSaid() async {
        let guide = SilentSpeechGuide()
        await guide.speak(GuidancePhrase(text: "Recording.", kind: .stateChange))
        await guide.speak(GuidancePhrase(text: "3", kind: .countdown))
        await guide.stop()
        let texts = await guide.spokenTexts
        XCTAssertEqual(texts, ["Recording.", "3"])
        let kinds = await guide.spoken.map(\.kind)
        XCTAssertEqual(kinds, [.stateChange, .countdown])
        let stops = await guide.stopCount
        XCTAssertEqual(stops, 1)
    }

    func testFixedCameraConditions() async {
        let ideal = await FixedCameraConditions().currentConditions()
        XCTAssertEqual(ideal, .ideal)
        XCTAssertEqual(ideal.selectedFrameRate, 240)
        XCTAssertEqual(ideal.thermalState, .nominal)
        let dim = CameraConditions(selectedFrameRate: 60, exposureDurationSeconds: 1.0 / 60, iso: 3200, freeDiskBytes: 100, thermalState: .critical)
        let reported = await FixedCameraConditions(dim).currentConditions()
        XCTAssertEqual(reported, dim)
        XCTAssertEqual(CameraConditions(), CameraConditions(selectedFrameRate: nil, exposureDurationSeconds: nil, iso: nil, freeDiskBytes: nil,
                                                            thermalState: nil, fieldOfViewDegrees: nil))
    }

    private func assertThrows(_ expected: ClipRecorderError, _ body: () async throws -> Void, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as ClipRecorderError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("unexpected \(error)", file: file, line: line)
        }
    }
}
