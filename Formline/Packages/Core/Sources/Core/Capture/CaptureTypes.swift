import Foundation

/// Measurements from the standing calibration step (runner stands still, in frame, before the run-through).
public struct StandingCalibration: Codable, Sendable, Equatable {
    /// Ankle→nose distance in pixels while standing. Scale uses this plus a head offset of 0.06 × height.
    public var ankleToNosePixels: Double
    /// Hip→knee + knee→ankle in pixels while standing; corrects scale if the runner later passes at a different distance.
    public var legLengthPixels: Double?
    /// Heel→toe angle vs the ground line while standing, per foot (S9 baseline). Needs FootPose.
    public var standingFootAngleLeftDegrees: Double?
    public var standingFootAngleRightDegrees: Double?
    /// Rear view: L-hip→R-hip angle vs horizontal while standing (R1 baseline).
    public var standingPelvisAngleDegrees: Double?

    public init(ankleToNosePixels: Double, legLengthPixels: Double? = nil,
                standingFootAngleLeftDegrees: Double? = nil, standingFootAngleRightDegrees: Double? = nil,
                standingPelvisAngleDegrees: Double? = nil) {
        self.ankleToNosePixels = ankleToNosePixels
        self.legLengthPixels = legLengthPixels
        self.standingFootAngleLeftDegrees = standingFootAngleLeftDegrees
        self.standingFootAngleRightDegrees = standingFootAngleRightDegrees
        self.standingPelvisAngleDegrees = standingPelvisAngleDegrees
    }

    public func standingFootAngle(_ side: BodySide) -> Double? {
        side == .left ? standingFootAngleLeftDegrees : standingFootAngleRightDegrees
    }
}

/// Capture quality terms, each 0…1 (1 = ideal). Term (c) of the confidence model (§4.7).
public struct CaptureQuality: Codable, Sendable, Equatable {
    /// 1 = camera exactly perpendicular to travel (side) or exactly behind (rear).
    public var perpendicularity: Double
    /// From the fps tier: 240 → 1.0, 120 → 0.85, 60 → 0.6, below → 0.3.
    public var frameRate: Double
    /// Runner height as a share of frame height, mapped to 0…1.
    public var runnerSize: Double
    /// Camera steadiness from device motion.
    public var steadiness: Double

    public init(perpendicularity: Double, frameRate: Double, runnerSize: Double, steadiness: Double) {
        self.perpendicularity = perpendicularity
        self.frameRate = frameRate
        self.runnerSize = runnerSize
        self.steadiness = steadiness
    }

    /// Single score for the confidence model: `0.4·min + 0.6·mean` of the four terms, same shape as §4.7.
    public var score: Double {
        let terms = [perpendicularity, frameRate, runnerSize, steadiness].map { min(1, max(0, $0)) }
        let mean = terms.reduce(0, +) / Double(terms.count)
        return 0.4 * (terms.min() ?? 0) + 0.6 * mean
    }

    public static func frameRateTerm(for tier: FPSTier) -> Double {
        switch tier {
        case .fps240: 1.0
        case .fps120: 0.85
        case .fps60: 0.6
        case .below60: 0.3
        }
    }
}

/// The conditions a clip was filmed under. Two sessions are comparable only when their fingerprints are close.
public struct CaptureFingerprint: Codable, Sendable, Equatable, Hashable {
    public var view: CameraView
    public var environment: CaptureEnvironment
    public var fpsTier: FPSTier
    /// Body side facing the camera in a side view.
    public var nearSide: BodySide?
    public var isImported: Bool
    /// Camera-to-runner distance bucket in metres (rounded to 0.5), when known.
    public var distanceBucketMeters: Double?
    /// Lens height bucket: 0 = hip height (ideal), ±1 = noticeably low/high.
    public var lensHeightBucket: Int?
    public var deviceModel: String?

    public init(view: CameraView, environment: CaptureEnvironment, fpsTier: FPSTier, nearSide: BodySide? = nil,
                isImported: Bool = false, distanceBucketMeters: Double? = nil, lensHeightBucket: Int? = nil, deviceModel: String? = nil) {
        self.view = view
        self.environment = environment
        self.fpsTier = fpsTier
        self.nearSide = nearSide
        self.isImported = isImported
        self.distanceBucketMeters = distanceBucketMeters
        self.lensHeightBucket = lensHeightBucket
        self.deviceModel = deviceModel
    }
}

/// Everything the analysis needs to know about how a clip was captured.
public struct CaptureMetadata: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var capturedAt: Date
    public var view: CameraView
    public var environment: CaptureEnvironment
    public var nominalFPS: Double
    public var resolution: PixelSize
    public var durationSeconds: TimeInterval
    /// Clips imported from the photo library skip the live gates, so confidence is reduced (`.importedClip`).
    public var isImported: Bool
    /// Belt speed the runner entered, m/s. Required for treadmill speed and step length.
    public var treadmillBeltSpeedMetersPerSecond: Double?
    /// Unit vector pointing at the ground in image space, from CoreMotion gravity during capture.
    /// `Vector2.imageDown` when unknown (imported clips), which also adds a confidence reason.
    public var gravityDown: Vector2
    public var hasMeasuredGravity: Bool
    public var calibration: StandingCalibration?
    public var quality: CaptureQuality
    public var fingerprint: CaptureFingerprint
    public var fatigueState: FatigueState
    public var shoeID: UUID?

    public init(id: UUID = UUID(), capturedAt: Date, view: CameraView, environment: CaptureEnvironment, nominalFPS: Double,
                resolution: PixelSize, durationSeconds: TimeInterval, isImported: Bool = false,
                treadmillBeltSpeedMetersPerSecond: Double? = nil, gravityDown: Vector2 = .imageDown, hasMeasuredGravity: Bool = true,
                calibration: StandingCalibration? = nil, quality: CaptureQuality, fingerprint: CaptureFingerprint,
                fatigueState: FatigueState = .unspecified, shoeID: UUID? = nil) {
        self.id = id
        self.capturedAt = capturedAt
        self.view = view
        self.environment = environment
        self.nominalFPS = nominalFPS
        self.resolution = resolution
        self.durationSeconds = durationSeconds
        self.isImported = isImported
        self.treadmillBeltSpeedMetersPerSecond = treadmillBeltSpeedMetersPerSecond
        self.gravityDown = gravityDown
        self.hasMeasuredGravity = hasMeasuredGravity
        self.calibration = calibration
        self.quality = quality
        self.fingerprint = fingerprint
        self.fatigueState = fatigueState
        self.shoeID = shoeID
    }

    public var fpsTier: FPSTier { FPSTier(fps: nominalFPS) }
}
