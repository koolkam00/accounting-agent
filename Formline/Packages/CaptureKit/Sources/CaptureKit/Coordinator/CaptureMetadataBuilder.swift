import Core
import Foundation

/// Assembles the `CaptureMetadata` of a clip filmed in Formline from what the capture observed.
struct CaptureMetadataBuilder: Sendable {
    var thresholds: LiveCheckThresholds

    struct Input: Sendable {
        var request: CaptureRequest
        var description: FrameSourceDescription
        var recorded: RecordedClip
        var capturedAt: Date
        var calibration: StandingCalibration?
        /// The runner standing for calibration (per-joint median), and the motion reading at that moment.
        var standingPose: PoseFrame?
        var standingMotion: MotionSample?
        var standingPerpendicularity: PerpendicularityEstimate?
        var statistics: RecordingStatistics
        var conditions: CameraConditions
    }

    func metadata(for input: Input) -> CaptureMetadata {
        let request = input.request
        let size = input.description.size
        let fps = input.conditions.selectedFrameRate ?? input.description.nominalFPS
        let gravity = input.statistics.gravityDown
        let standingShare = input.standingPose.flatMap {
            RunnerFraming.measure(pose: $0, frameSize: size, gravityDown: input.standingMotion?.gravityDown ?? gravity ?? .imageDown,
                                  minimumConfidence: thresholds.minimumJointConfidence).heightShareOfFrame
        }
        let quality = CaptureQualityScorer().quality(for: CaptureQualityScorer.Input(
            perpendicularity: input.standingPerpendicularity, nominalFPS: fps,
            runnerHeightShare: standingShare ?? input.statistics.medianRunnerHeightShare,
            steadiness: input.statistics.meanSteadiness))
        let fingerprint = CaptureFingerprintBuilder(thresholds: thresholds).fingerprint(for: CaptureFingerprintBuilder.Input(
            view: request.view, environment: request.environment, nominalFPS: fps, isImported: false,
            referencePose: input.standingPose, frameSize: size, motion: input.standingMotion ?? input.statistics.lastMotion,
            fieldOfViewDegrees: input.conditions.fieldOfViewDegrees, runnerHeightCm: request.profile.heightCm,
            deviceModel: request.deviceModel))
        return CaptureMetadata(
            id: request.clipID, capturedAt: input.capturedAt, view: request.view, environment: request.environment,
            nominalFPS: fps, resolution: size, durationSeconds: input.recorded.durationSeconds, isImported: false,
            treadmillBeltSpeedMetersPerSecond: request.environment == .treadmill ? request.treadmillBeltSpeedMetersPerSecond : nil,
            gravityDown: gravity ?? .imageDown, hasMeasuredGravity: gravity != nil, calibration: input.calibration,
            quality: quality, fingerprint: fingerprint, fatigueState: request.fatigueState, shoeID: request.shoeID)
    }
}
