import Core
import Foundation

/// Drives one guided capture from start to clip, using abstractions only: a `FrameSource` for the live picture,
/// a `PoseProvider` for low-rate live pose, a `MotionSource`, a `ClipRecorder`, a `SpeechGuiding` voice, the
/// `CaptureFlow` state machine and the `LiveCheckEvaluator`. The same code runs on a device (camera, Vision,
/// CoreMotion, movie file) and in the simulator (synthetic frames, synthetic pose, fixed motion, JSON clip).
///
/// Everything is paced by the frames: time is the frame timestamps, so a run is deterministic for a given
/// source. Nothing here touches the network, sound capture, or a store.
///
/// ```swift
/// let coordinator = CaptureCoordinator(request: request, dependencies: dependencies)
/// Task { for await snapshot in coordinator.snapshots { model.show(snapshot) } }
/// let outcome = await coordinator.run()          // .captured(CapturedClip) / .cancelled / .failed(reason)
/// ```
public actor CaptureCoordinator {
    /// The ports a capture needs.
    public struct Dependencies: Sendable {
        public var frameSource: any FrameSource
        public var poseProvider: any PoseProvider
        public var motion: any MotionSource
        public var recorder: any ClipRecorder
        public var speech: any SpeechGuiding
        public var conditions: any CameraConditionsProviding
        public var clock: any DateProviding
        /// Heel and toe keypoints for the standing calibration (the S9 baseline). `nil`, or a provider that is
        /// not available, leaves the standing foot angles out; nothing else in the capture needs them.
        public var footProvider: (any FootKeypointProvider)?

        public init(frameSource: any FrameSource, poseProvider: any PoseProvider, motion: any MotionSource, recorder: any ClipRecorder,
                    speech: any SpeechGuiding, conditions: any CameraConditionsProviding, clock: any DateProviding,
                    footProvider: (any FootKeypointProvider)? = nil) {
            self.frameSource = frameSource
            self.poseProvider = poseProvider
            self.motion = motion
            self.recorder = recorder
            self.speech = speech
            self.conditions = conditions
            self.clock = clock
            self.footProvider = footProvider
        }
    }

    public struct Configuration: Sendable, Equatable {
        /// Shortest time between two live-pose evaluations, seconds (15 per second by default). The live gates do
        /// not need every frame, and pose detection at 240 fps would starve the recording.
        public var livePoseIntervalSeconds: TimeInterval = 1.0 / 15
        /// How long every blocking check must pass before calibration starts.
        public var readinessHoldSeconds: TimeInterval = ReadinessDebouncer.defaultHoldSeconds
        /// How long a check must fail before readiness is lost again.
        public var readinessGraceSeconds: TimeInterval = ReadinessDebouncer.defaultGraceSeconds
        public var calibration = StandingCalibrator.Configuration()
        public var guidance = GuidanceScript.Configuration()
        /// Snapshots kept for a consumer that has fallen behind; older ones are dropped.
        public var snapshotBufferLimit = 1024

        public init() {}
    }

    /// Every change of what the capture screen should show, then the stream finishes when the capture ends.
    /// One consumer only (an `AsyncStream` shares its elements out between consumers).
    public nonisolated let snapshots: AsyncStream<CaptureSnapshot>
    /// The most recent snapshot.
    public private(set) var snapshot = CaptureSnapshot.initial

    let request: CaptureRequest
    let dependencies: Dependencies
    let configuration: Configuration
    let evaluator: LiveCheckEvaluator
    private let continuation: AsyncStream<CaptureSnapshot>.Continuation

    var flow: CaptureFlow
    var debouncer: ReadinessDebouncer
    var calibrator: StandingCalibrator
    var guidance: GuidanceScript
    var passCounter = PassCounter()
    var statistics = RecordingStatistics()

    var description: FrameSourceDescription?
    var lastFrameTimestamp: TimeInterval?
    var lastLivePoseTimestamp: TimeInterval?
    var latestChecks: [LiveCheckResult] = []
    var latestReadiness = CaptureReadiness.notReady
    var latestConditions = CameraConditions()
    var calibrationProgress: Double?
    var standingPose: PoseFrame?
    var standingMotion: MotionSample?
    var standingPerpendicularity: PerpendicularityEstimate?
    var capturedAt: Date?
    var recorded: RecordedClip?
    var pendingCommands: [CaptureEvent] = []
    var needsPublish = false

    private var loopTask: Task<CaptureOutcome, Never>?
    private var finalOutcome: CaptureOutcome?
    private var cancelRequested = false

    public init(request: CaptureRequest, dependencies: Dependencies, evaluator: LiveCheckEvaluator = LiveCheckEvaluator(),
                configuration: Configuration = Configuration()) {
        self.request = request
        self.dependencies = dependencies
        self.configuration = configuration
        self.evaluator = evaluator
        flow = CaptureFlow(configuration: request.flow)
        debouncer = ReadinessDebouncer(holdSeconds: configuration.readinessHoldSeconds, graceSeconds: configuration.readinessGraceSeconds)
        calibrator = StandingCalibrator(configuration: configuration.calibration)
        guidance = GuidanceScript(environment: request.environment, configuration: configuration.guidance)
        let stream = AsyncStream<CaptureSnapshot>.makeStream(bufferingPolicy: .bufferingNewest(max(1, configuration.snapshotBufferLimit)))
        snapshots = stream.stream
        continuation = stream.continuation
    }

    /// The state the capture is in right now.
    public var state: CaptureFlowState { flow.state }

    /// Runs the capture to its end and returns how it ended. Cancelling the calling task cancels the capture.
    /// Calling it again returns the same outcome; a coordinator films one clip.
    public func run() async -> CaptureOutcome {
        if let finalOutcome { return finalOutcome }
        if let loopTask { return await loopTask.value }
        let loop = Task { await self.drive() }
        loopTask = loop
        return await withTaskCancellationHandler {
            await loop.value
        } onCancel: {
            loop.cancel()
        }
    }

    /// The runner backed out. Takes effect at once, even when no frames are arriving.
    public func cancel() {
        cancelRequested = true
        pendingCommands.append(.cancel)
        loopTask?.cancel()
    }

    /// Start recording now instead of waiting for the countdown (a tap, or the Watch remote). Only acts while armed.
    public func requestStart() {
        pendingCommands.append(.startRequested)
    }

    /// Stop recording now and keep the clip. Only acts while recording.
    public func requestStop() {
        pendingCommands.append(.stopRequested)
    }

    // MARK: - The run

    private func drive() async -> CaptureOutcome {
        if cancelRequested {
            await send(.cancel)
            return finishRun()
        }
        await send(.begin)
        do {
            description = try await dependencies.frameSource.describe()
        } catch {
            await send(.failure(.cameraUnavailable))
            return finishRun()
        }
        publishIfChanged()
        do {
            for try await frame in dependencies.frameSource.frames() {
                await process(frame)
                if flow.state.isFinished { break }
            }
        } catch {
            if !flow.state.isFinished { await send(.failure(.cameraStopped)) }
        }
        if !flow.state.isFinished {
            await send(cancelRequested || Task.isCancelled ? .cancel : .sourceEnded)
        }
        return finishRun()
    }

    private func finishRun() -> CaptureOutcome {
        let outcome: CaptureOutcome
        switch flow.state {
        case .reviewing:
            outcome = capturedClip().map(CaptureOutcome.captured) ?? .failed(.nothingRecorded)
        case .cancelled:
            outcome = .cancelled
        case .failed(let reason):
            outcome = .failed(reason)
        case .setup, .checking, .calibrating, .armed, .recording:
            outcome = .failed(.cameraStopped)
        }
        finalOutcome = outcome
        publishIfChanged()
        continuation.finish()
        return outcome
    }

    private func capturedClip() -> CapturedClip? {
        guard let recorded, let description else { return nil }
        let metadata = CaptureMetadataBuilder(thresholds: evaluator.thresholds).metadata(for: CaptureMetadataBuilder.Input(
            request: request, description: description, recorded: recorded, capturedAt: capturedAt ?? dependencies.clock.now(),
            calibration: flow.calibration, standingPose: standingPose, standingMotion: standingMotion,
            standingPerpendicularity: standingPerpendicularity, statistics: statistics, conditions: latestConditions))
        return CapturedClip(clipURL: recorded.url, metadata: metadata, stopReason: flow.stopReason ?? .manual,
                            frameCount: recorded.frameCount, droppedFrameCount: recorded.droppedFrameCount)
    }

    // MARK: - Snapshots

    func publishIfChanged() {
        needsPublish = false
        let next = CaptureSnapshot(state: flow.state, checks: latestChecks, readiness: latestReadiness,
                                   countdownSeconds: flow.countdownSeconds, elapsedSeconds: flow.recordingElapsed,
                                   calibrationProgress: flow.state == .calibrating ? calibrationProgress : nil,
                                   passesCompleted: flow.passesCompleted)
        guard next != snapshot else { return }
        snapshot = next
        continuation.yield(next)
    }
}
