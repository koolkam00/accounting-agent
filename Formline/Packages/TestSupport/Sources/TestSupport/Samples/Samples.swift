import Core
import Foundation

/// Hand-made values with sensible defaults, for tests and previews that need "some valid X" without building one
/// field by field. Everything is deterministic: fixed dates, seed-derived identifiers.
public enum Samples {
    /// 2026-01-01 00:00:00 UTC. The default date of every sample.
    public static let referenceDate = Date(timeIntervalSince1970: 1_767_225_600)

    /// A stable identifier for a seed: the same seed always gives the same (version-4 formatted) UUID.
    public static func uuid(seed: UInt64) -> UUID {
        var generator = SeededGenerator(seed: seed ^ 0x466F_726D_6C69_6E65)
        let high = generator.next()
        let low = generator.next()
        func byte(_ value: UInt64, _ index: UInt64) -> UInt8 { UInt8(truncatingIfNeeded: value >> (8 * (7 - index))) }
        return UUID(uuid: (
            byte(high, 0), byte(high, 1), byte(high, 2), byte(high, 3), byte(high, 4), byte(high, 5),
            (byte(high, 6) & 0x0F) | 0x40, byte(high, 7),
            (byte(low, 0) & 0x3F) | 0x80, byte(low, 1), byte(low, 2), byte(low, 3), byte(low, 4), byte(low, 5), byte(low, 6), byte(low, 7)
        ))
    }

    /// A stable identifier for a small integer, e.g. `Samples.uuid(1)`.
    public static func uuid(_ number: Int) -> UUID { uuid(seed: UInt64(truncatingIfNeeded: number)) }

    /// A 175 cm runner with the default leg length (0.53 × height) unless told otherwise.
    public static func runnerProfile(heightCm: Double? = 175, legLengthCmOverride: Double? = nil, displayName: String? = "Sample runner") -> RunnerProfile {
        RunnerProfile(heightCm: heightCm, legLengthCmOverride: legLengthCmOverride, displayName: displayName)
    }

    /// The calibration of a 175 cm runner at about 339 px/m (the default treadmill scale): ankle→nose 558 px,
    /// thigh + shank 291 px, feet flat.
    public static func standingCalibration(ankleToNosePixels: Double = 558, legLengthPixels: Double? = 291,
                                           standingFootAngleLeftDegrees: Double? = 0, standingFootAngleRightDegrees: Double? = 0,
                                           standingPelvisAngleDegrees: Double? = nil) -> StandingCalibration {
        StandingCalibration(ankleToNosePixels: ankleToNosePixels, legLengthPixels: legLengthPixels,
                            standingFootAngleLeftDegrees: standingFootAngleLeftDegrees,
                            standingFootAngleRightDegrees: standingFootAngleRightDegrees,
                            standingPelvisAngleDegrees: standingPelvisAngleDegrees)
    }

    /// Ideal conditions by default: perpendicular camera, steady, runner large in frame; the frame-rate term
    /// follows `fps`.
    public static func captureQuality(perpendicularity: Double = 1, fps: Double = 240, runnerSize: Double = 1, steadiness: Double = 1) -> CaptureQuality {
        CaptureQuality(perpendicularity: perpendicularity, frameRate: CaptureQuality.frameRateTerm(for: FPSTier(fps: fps)),
                       runnerSize: runnerSize, steadiness: steadiness)
    }

    /// A live (not imported) side-view treadmill capture at 240 fps by default. The fingerprint is derived from
    /// the other arguments unless one is passed. The treadmill belt speed defaults to 3.3 m/s on a treadmill and
    /// is `nil` outdoors.
    public static func captureMetadata(
        id: UUID = Samples.uuid(1),
        capturedAt: Date = Samples.referenceDate,
        view: CameraView = .side,
        environment: CaptureEnvironment = .treadmill,
        fps: Double = 240,
        resolution: PixelSize = PixelSize(width: 1920, height: 1080),
        durationSeconds: TimeInterval = 10,
        isImported: Bool = false,
        treadmillBeltSpeedMetersPerSecond: Double? = nil,
        gravityDown: Vector2 = .imageDown,
        hasMeasuredGravity: Bool = true,
        calibration: StandingCalibration? = Samples.standingCalibration(),
        quality: CaptureQuality? = nil,
        nearSide: BodySide? = .right,
        fingerprint: CaptureFingerprint? = nil,
        fatigueState: FatigueState = .unspecified,
        shoeID: UUID? = nil
    ) -> CaptureMetadata {
        let tier = FPSTier(fps: fps)
        let beltSpeed = environment == .treadmill ? (treadmillBeltSpeedMetersPerSecond ?? 3.3) : treadmillBeltSpeedMetersPerSecond
        return CaptureMetadata(
            id: id, capturedAt: capturedAt, view: view, environment: environment, nominalFPS: fps, resolution: resolution,
            durationSeconds: durationSeconds, isImported: isImported,
            treadmillBeltSpeedMetersPerSecond: beltSpeed,
            gravityDown: gravityDown, hasMeasuredGravity: hasMeasuredGravity, calibration: calibration,
            quality: quality ?? captureQuality(fps: fps),
            fingerprint: fingerprint ?? CaptureFingerprint(view: view, environment: environment, fpsTier: tier,
                                                           nearSide: view == .side ? nearSide : nil, isImported: isImported,
                                                           distanceBucketMeters: 3, lensHeightBucket: 0, deviceModel: "Sample"),
            fatigueState: fatigueState, shoeID: shoeID)
    }

    /// Version 1 of everything, analysed with the synthetic pose model.
    public static func analysisVersion(pipeline: Int = 1, gait: Int = 1, metrics: Int = 1, bands: Int = 1,
                                       poseModel: String = "synthetic-body-2d") -> AnalysisVersion {
        AnalysisVersion(pipeline: pipeline, gait: gait, metrics: metrics, bands: bands, poseModel: poseModel)
    }

    /// A gait event at `time`; its frame index is the nearest frame at `fps` (0 when `time × fps` is not a
    /// finite number an `Int` can hold).
    public static func gaitEvent(_ kind: GaitEventKind = .initialContact, side: BodySide = .right, time: TimeInterval = 0,
                                 fps: Double = 240, keypointConfidence: Double = 0.9) -> GaitEvent {
        let frame = (time * fps).rounded()
        let frameIndex = frame.isFinite && abs(frame) < 1e15 ? Int(frame) : 0
        return GaitEvent(kind: kind, side: side, frameIndex: frameIndex, time: time, keypointConfidence: keypointConfidence)
    }

    /// A regular treadmill gait: `stepCount` alternating contacts starting with the near side, each with its
    /// toe-off and the contacts that close its step and stride (where they exist), one pass, all steps valid.
    public static func gaitAnalysis(stepCount: Int = 12, cadenceSPM: Double = 170, contactTimeMs: Double = 250, fps: Double = 240,
                                    speedMetersPerSecond: Double? = 3.3, nearSide: BodySide = .right,
                                    direction: TravelDirection = .leftToRight, metersPerPixel: Double = 0.00295,
                                    usedFootKeypoints: Bool = false) -> GaitAnalysis {
        let stepTime = 60 / cadenceSPM
        let count = max(0, stepCount)
        let contacts = (0..<count).map { index in
            gaitEvent(.initialContact, side: index % 2 == 0 ? nearSide : nearSide.opposite, time: 0.1 + Double(index) * stepTime, fps: fps)
        }
        var events: [GaitEvent] = []
        var steps: [Step] = []
        for (index, contact) in contacts.enumerated() {
            let toeOff = gaitEvent(.toeOff, side: contact.side, time: contact.time + contactTimeMs / 1000, fps: fps)
            events.append(contact)
            events.append(toeOff)
            steps.append(Step(index: index, passIndex: 0, side: contact.side, isNearSide: contact.side == nearSide, initialContact: contact,
                              toeOff: toeOff, nextContralateralContact: index + 1 < count ? contacts[index + 1] : nil,
                              nextIpsilateralContact: index + 2 < count ? contacts[index + 2] : nil))
        }
        events.sort { $0.time < $1.time }
        let lastFrame = events.map(\.frameIndex).max() ?? 0
        return GaitAnalysis(
            events: events, steps: steps,
            passes: [RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: lastFrame, direction: direction, nearSide: nearSide)],
            scale: ScaleEstimate(metersPerPixel: metersPerPixel, method: .standingHeight, relativeUncertainty: 0.03),
            speedMetersPerSecond: speedMetersPerSecond, speedSource: speedMetersPerSecond == nil ? nil : .treadmillEntered,
            legLengthPixels: 291, rejectedFrameIndices: [], usedFootKeypoints: usedFootKeypoints)
    }
}
