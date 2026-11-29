import Core
import Foundation

/// Describes a clip that was not filmed in Formline (picked from the photo library).
///
/// Such a clip skipped every live gate, so the metadata says so honestly: `isImported = true`, gravity unknown
/// (`gravityDown = .imageDown`, `hasMeasuredGravity = false`), no standing calibration, and a capture quality
/// estimated from the poses alone — steadiness cannot be known and gets the "unknown" value.
public struct ImportedClipInspector: Sendable {
    /// Share of frames that must agree on which side faces the camera before the fingerprint names a side.
    public static let nearSideAgreementShare = 0.9

    private let clock: any DateProviding
    private let thresholds: LiveCheckThresholds

    public init(clock: any DateProviding = SystemDateProvider(), thresholds: LiveCheckThresholds = LiveCheckThresholds()) {
        self.clock = clock
        self.thresholds = thresholds
    }

    /// What is known about the imported clip.
    public struct Input: Sendable, Equatable {
        public var id: UUID
        /// The clip as its frame source describes it.
        public var description: FrameSourceDescription
        /// Poses of the runner found in the clip (any subset of frames, in time order).
        public var poses: [PoseFrame]
        public var view: CameraView
        public var environment: CaptureEnvironment
        public var treadmillBeltSpeedMetersPerSecond: Double?
        /// When the clip was filmed, if the file says; otherwise the import time is used.
        public var recordedAt: Date?
        public var fatigueState: FatigueState
        public var shoeID: UUID?

        public init(id: UUID = UUID(), description: FrameSourceDescription, poses: [PoseFrame], view: CameraView = .side,
                    environment: CaptureEnvironment, treadmillBeltSpeedMetersPerSecond: Double? = nil, recordedAt: Date? = nil,
                    fatigueState: FatigueState = .unspecified, shoeID: UUID? = nil) {
            self.id = id
            self.description = description
            self.poses = poses
            self.view = view
            self.environment = environment
            self.treadmillBeltSpeedMetersPerSecond = treadmillBeltSpeedMetersPerSecond
            self.recordedAt = recordedAt
            self.fatigueState = fatigueState
            self.shoeID = shoeID
        }
    }

    public func metadata(for input: Input) -> CaptureMetadata {
        let size = input.description.size
        let minimumConfidence = thresholds.minimumJointConfidence
        let shares = input.poses.compactMap {
            RunnerFraming.measure(pose: $0, frameSize: size, gravityDown: .imageDown, minimumConfidence: minimumConfidence).heightShareOfFrame
        }
        let perpendicularity = PerpendicularityEstimator(minimumJointConfidence: minimumConfidence)
            .estimate(frames: input.poses, gravityDown: .imageDown, view: input.view)
        let quality = CaptureQualityScorer().quality(for: CaptureQualityScorer.Input(
            perpendicularity: perpendicularity, nominalFPS: input.description.nominalFPS,
            runnerHeightShare: Stats.median(shares), steadiness: nil))

        var fingerprint = CaptureFingerprintBuilder(thresholds: thresholds).fingerprint(for: CaptureFingerprintBuilder.Input(
            view: input.view, environment: input.environment, nominalFPS: input.description.nominalFPS, isImported: true,
            referencePose: nil, frameSize: size))
        fingerprint.nearSide = input.view == .side ? agreedNearSide(of: input.poses) : nil

        return CaptureMetadata(
            id: input.id, capturedAt: input.recordedAt ?? clock.now(), view: input.view, environment: input.environment,
            nominalFPS: input.description.nominalFPS, resolution: size,
            durationSeconds: input.description.durationSeconds ?? Self.span(of: input.poses, fps: input.description.nominalFPS),
            isImported: true,
            treadmillBeltSpeedMetersPerSecond: input.environment == .treadmill ? input.treadmillBeltSpeedMetersPerSecond : nil,
            gravityDown: .imageDown, hasMeasuredGravity: false, calibration: nil, quality: quality, fingerprint: fingerprint,
            fatigueState: input.fatigueState, shoeID: input.shoeID)
    }

    /// The side facing the camera when nearly every frame agrees; `nil` for an out-and-back clip or when unclear.
    private func agreedNearSide(of poses: [PoseFrame]) -> BodySide? {
        let sides = poses.compactMap { CaptureFingerprintBuilder.nearSide(of: $0, gravityDown: .imageDown, minimumConfidence: thresholds.minimumJointConfidence) }
        guard !sides.isEmpty else { return nil }
        let leftShare = Double(sides.filter { $0 == .left }.count) / Double(sides.count)
        if leftShare >= Self.nearSideAgreementShare { return .left }
        if 1 - leftShare >= Self.nearSideAgreementShare { return .right }
        return nil
    }

    private static func span(of poses: [PoseFrame], fps: Double) -> TimeInterval {
        guard let first = poses.first, let last = poses.last else { return 0 }
        return last.timestamp - first.timestamp + (fps > 0 ? 1 / fps : 0)
    }
}
