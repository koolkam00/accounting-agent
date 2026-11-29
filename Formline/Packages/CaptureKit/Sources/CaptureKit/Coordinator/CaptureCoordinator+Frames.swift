import Core
import Foundation

/// What happens for each live frame.
extension CaptureCoordinator {
    func process(_ frame: VideoFrame) async {
        while !pendingCommands.isEmpty, !flow.state.isFinished {
            await send(pendingCommands.removeFirst())
        }
        guard !flow.state.isFinished else { return }

        let elapsed = lastFrameTimestamp.map { max(0, frame.timestamp - $0) } ?? 0
        lastFrameTimestamp = frame.timestamp
        let countdownBefore = flow.countdownSeconds
        if flow.state == .armed || flow.state == .recording {
            await send(.tick(elapsed))
        }
        if flow.state == .recording {
            do {
                try await dependencies.recorder.append(frame)
            } catch {
                await send(.failure(.recorderFailed))
            }
        }
        if !flow.state.isFinished, isLivePoseDue(at: frame.timestamp) {
            await evaluateLive(frame)
        }
        if flow.state == .armed, let seconds = flow.countdownSeconds,
           let phrase = guidance.countdown(secondsRemaining: seconds, at: frame.timestamp) {
            await dependencies.speech.speak(phrase)
        }
        if needsPublish || flow.countdownSeconds != countdownBefore {
            publishIfChanged()
        }
    }

    private func isLivePoseDue(at timestamp: TimeInterval) -> Bool {
        guard let last = lastLivePoseTimestamp else { return true }
        // A hair of slack so that every 16th frame at 240 fps counts as 1/15 s apart.
        return timestamp < last || timestamp - last >= configuration.livePoseIntervalSeconds - 1e-9
    }

    /// Runs the pose detector on this frame and feeds the gates, the calibration, the pass counter and the voice.
    private func evaluateLive(_ frame: VideoFrame) async {
        lastLivePoseTimestamp = frame.timestamp
        needsPublish = true
        let people = (try? await dependencies.poseProvider.poses(in: frame)) ?? []
        let motion = await dependencies.motion.currentSample()
        let conditions = await dependencies.conditions.currentConditions()
        latestConditions = conditions
        statistics.observe(motion)

        let minimumConfidence = evaluator.thresholds.minimumJointConfidence
        let gravity = motion?.gravityDown ?? .imageDown
        let runner = RunnerCandidate.pick(from: people, gravityDown: gravity, minimumConfidence: minimumConfidence)
        let input = LiveCheckInput(
            pose: runner, frameSize: frame.size, motion: motion,
            // The rate of the frames actually arriving; the camera's own report is the fallback.
            selectedFrameRate: description?.nominalFPS ?? conditions.selectedFrameRate,
            exposureDurationSeconds: conditions.exposureDurationSeconds, iso: conditions.iso, peopleCount: people.count,
            freeDiskBytes: conditions.freeDiskBytes, thermalState: conditions.thermalState,
            fieldOfViewDegrees: conditions.fieldOfViewDegrees, view: request.view, environment: request.environment,
            treadmillSpeedMetersPerSecond: request.treadmillBeltSpeedMetersPerSecond, runnerHeightCm: request.profile.heightCm)
        latestChecks = evaluator.evaluate(input)
        latestReadiness = debouncer.update(results: latestChecks, at: frame.timestamp)
        await send(.checksUpdated(isReady: latestReadiness.isReady, isDeviceReady: latestReadiness.isDeviceReady))

        if flow.state == .calibrating {
            await calibrate(with: runner, in: frame, motion: motion, gravity: gravity)
        }
        if flow.state == .recording {
            await observeRecording(runner: runner, motion: motion, gravity: gravity, frame: frame)
        }
        if let phrase = guidance.hint(for: latestChecks, state: flow.state, at: frame.timestamp) {
            await dependencies.speech.speak(phrase)
        }
    }

    private func calibrate(with runner: PoseFrame?, in frame: VideoFrame, motion: MotionSample?, gravity: Vector2) async {
        guard var runner else {
            calibrator.reset()
            calibrationProgress = 0
            return
        }
        if let footProvider = dependencies.footProvider, footProvider.isAvailable,
           let feet = try? await footProvider.footKeypoints(in: frame, body: runner) {
            runner.joints.merge(feet) { body, _ in body }
        }
        switch calibrator.add(runner, gravityDown: gravity) {
        case .collecting(let fraction):
            calibrationProgress = fraction
        case .complete(let calibration):
            let minimumConfidence = evaluator.thresholds.minimumJointConfidence
            let frames = calibrator.stableFrames
            let pose = StandingCalibrator.medianPose(of: frames, minimumConfidence: minimumConfidence)
            standingPose = pose
            standingMotion = motion
            // The median pose has most keypoint jitter removed, so the unsigned separation is nearly unbiased.
            standingPerpendicularity = PerpendicularityEstimator(minimumJointConfidence: minimumConfidence)
                .estimate(pose: pose, gravityDown: gravity, view: request.view)
                .map { PerpendicularityEstimate(yawDegrees: $0.yawDegrees, score: $0.score, frameCount: frames.count) }
            calibrationProgress = 1
            await send(.calibrationCompleted(calibration))
        }
    }

    private func observeRecording(runner: PoseFrame?, motion: MotionSample?, gravity: Vector2, frame: VideoFrame) async {
        let minimumConfidence = evaluator.thresholds.minimumJointConfidence
        let share = runner.flatMap {
            RunnerFraming.measure(pose: $0, frameSize: frame.size, gravityDown: gravity, minimumConfidence: minimumConfidence).heightShareOfFrame
        }
        statistics.record(motion: motion, runnerHeightShare: share)
        guard request.environment == .outdoor else { return }
        let position = runner.flatMap { RunnerCandidate.horizontalPosition(of: $0, minimumConfidence: minimumConfidence) }
        if passCounter.update(runnerX: position, frameWidth: frame.size.width, at: frame.timestamp) {
            await send(.passCompleted)
        }
    }
}
