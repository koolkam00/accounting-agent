import Core
import Foundation

/// The facts about a clip that the confidence caps of the spec tables depend on. One value per analysed clip.
public struct MeasurementConditions: Sendable, Equatable {
    public var view: CameraView
    public var environment: CaptureEnvironment
    public var fpsTier: FPSTier
    /// Term (c) of the confidence model and the source of the perpendicularity / size / steadiness reasons.
    public var captureQuality: CaptureQuality
    /// Imported clips skipped the live capture gates.
    public var isImported: Bool
    /// False when gravity was not recorded and the image axes had to stand in for it.
    public var hasMeasuredGravity: Bool
    /// FootPose heel/toe keypoints are in the track, drove event detection, and flag `footPose` is on.
    public var footModelAvailable: Bool
    /// The pixel→metre scale is missing or came from the leg-length fallback.
    public var scaleIsUncertain: Bool
    /// More than one travel direction was filmed (S13 needs both).
    public var hasBothDirections: Bool
    /// Running speed used for speed-aware bands; `nil` = unknown.
    public var speedMetersPerSecond: Double?

    public init(view: CameraView, environment: CaptureEnvironment, fpsTier: FPSTier, captureQuality: CaptureQuality,
                isImported: Bool = false, hasMeasuredGravity: Bool = true, footModelAvailable: Bool = true,
                scaleIsUncertain: Bool = false, hasBothDirections: Bool = false, speedMetersPerSecond: Double? = nil) {
        self.view = view
        self.environment = environment
        self.fpsTier = fpsTier
        self.captureQuality = captureQuality
        self.isImported = isImported
        self.hasMeasuredGravity = hasMeasuredGravity
        self.footModelAvailable = footModelAvailable
        self.scaleIsUncertain = scaleIsUncertain
        self.hasBothDirections = hasBothDirections
        self.speedMetersPerSecond = speedMetersPerSecond
    }

    /// Reads the conditions off a clip.
    ///
    /// FootPose counts as available only when all three hold: the track carries heel/toe keypoints, GaitKit used
    /// them for events, and flag `footPose` is on (spec §4.1: "no model file, or flag `footPose` off" → fallback).
    /// The scale counts as uncertain when there is none or it came from `.legLengthFallback`.
    public init(capture: CaptureMetadata, gait: GaitAnalysis, track: PoseTrack, flags: FeatureFlags, speedMetersPerSecond: Double?) {
        let scaleIsUncertain: Bool
        if let scale = gait.scale {
            scaleIsUncertain = scale.method == .legLengthFallback
        } else {
            scaleIsUncertain = true
        }
        self.init(
            view: capture.view,
            environment: capture.environment,
            fpsTier: capture.fpsTier,
            captureQuality: capture.quality,
            isImported: capture.isImported,
            hasMeasuredGravity: capture.hasMeasuredGravity,
            footModelAvailable: track.hasFootKeypoints && gait.usedFootKeypoints && flags.isEnabled(.footPose),
            scaleIsUncertain: scaleIsUncertain,
            hasBothDirections: Set(gait.passes.map(\.direction)).count > 1,
            speedMetersPerSecond: speedMetersPerSecond)
    }
}
