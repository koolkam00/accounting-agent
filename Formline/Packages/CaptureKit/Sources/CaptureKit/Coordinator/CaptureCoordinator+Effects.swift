import Core
import Foundation

/// Feeding events to the state machine and carrying out what it asks for.
extension CaptureCoordinator {
    /// Sends an event, performs the effects, sends any event the effects give rise to (a recorder that fails to
    /// start, for instance), and announces the state the capture ends up in.
    func send(_ event: CaptureEvent) async {
        let stateBefore = flow.state
        var queue = [event]
        while !queue.isEmpty {
            let effects = flow.handle(queue.removeFirst())
            for effect in effects {
                if let followUp = await perform(effect) { queue.append(followUp) }
            }
        }
        guard flow.state != stateBefore else { return }
        needsPublish = true
        let countdown = Int(request.flow.armedCountdownSeconds.rounded(.up))
        if let phrase = guidance.stateChanged(from: stateBefore, to: flow.state, countdownSeconds: countdown, at: lastFrameTimestamp ?? 0) {
            await dependencies.speech.speak(phrase)
        }
    }

    /// Carries out one effect. Returns an event when the effect itself went wrong.
    private func perform(_ effect: CaptureEffect) async -> CaptureEvent? {
        switch effect {
        case .startSensors:
            await dependencies.motion.start(orientation: request.orientation)
            return nil
        case .stopSensors:
            await dependencies.motion.stop()
            return nil
        case .resetCalibration:
            calibrator.reset()
            calibrationProgress = nil
            standingPose = nil
            standingMotion = nil
            standingPerpendicularity = nil
            return nil
        case .startRecording:
            return await startRecording()
        case .stopRecording:
            do {
                recorded = try await dependencies.recorder.finish()
                return nil
            } catch ClipRecorderError.nothingRecorded {
                return .failure(.nothingRecorded)
            } catch {
                return .failure(.recorderFailed)
            }
        case .discardRecording:
            await dependencies.recorder.discard()
            recorded = nil
            return nil
        }
    }

    private func startRecording() async -> CaptureEvent? {
        guard let description else { return .failure(.cameraUnavailable) }
        capturedAt = dependencies.clock.now()
        var fresh = RecordingStatistics()
        fresh.observe(statistics.lastMotion)
        statistics = fresh
        passCounter.reset()
        do {
            try await dependencies.recorder.begin(ClipRecordingRequest(outputURL: request.outputURL, nominalFPS: description.nominalFPS,
                                                                       size: description.size))
            return nil
        } catch {
            return .failure(.recorderFailed)
        }
    }
}
