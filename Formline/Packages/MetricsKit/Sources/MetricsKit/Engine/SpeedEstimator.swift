import Core
import Foundation

/// The runner's speed for this clip, and where it came from.
struct SpeedEstimate: Sendable, Equatable {
    var metersPerSecond: Double?
    var source: SpeedSource?
    /// Overground, measured here: one speed per pass.
    var passSpeeds: [Double] = []
    /// Mean hip keypoint confidence in the frames the speed was read from; 1 for an entered or supplied speed.
    var keypointConfidence: Double = 1
    /// False for an entered belt speed.
    var usesScale: Bool = false
    /// Why the speed is unknown, when it is.
    var unavailableReasons: [ConfidenceReason] = []
}

/// **S11 Speed** — spec: "overground: hipMid travel ÷ time (scaled); treadmill: entered belt speed".
///
/// Order of precedence:
/// 1. treadmill: the belt speed the runner entered (`CaptureMetadata.treadmillBeltSpeedMetersPerSecond`);
/// 2. a speed GaitKit already attached to the analysis, so the S11 value and `SessionAnalysis.speedMetersPerSecond`
///    cannot disagree;
/// 3. overground with a scale: hipMid travel along the direction of travel ÷ time over each pass, pooled over
///    passes as total travel ÷ total time. The first and last tenth of a second of a pass are left out: a
///    zero-phase smoother cannot cancel its lag at the two ends of a stretch, which would shorten the travel.
enum SpeedEstimator {
    /// A pass shorter than this (after trimming) is not used for speed.
    static let minimumPassSeconds = 0.25
    /// Time left out at each end of a pass.
    static let edgeTrimSeconds = 0.1

    static func estimate(capture: CaptureMetadata, gait: GaitAnalysis, series: PoseSeries, passes: [PassGeometry]) -> SpeedEstimate {
        if capture.environment == .treadmill {
            if let belt = capture.treadmillBeltSpeedMetersPerSecond, belt.isFinite, belt > 0 {
                return SpeedEstimate(metersPerSecond: belt, source: .treadmillEntered)
            }
            if let supplied = gait.speedMetersPerSecond, supplied.isFinite, supplied > 0, gait.speedSource == .treadmillEntered {
                return SpeedEstimate(metersPerSecond: supplied, source: .treadmillEntered)
            }
            return SpeedEstimate(unavailableReasons: [.speedUnknown])
        }
        if let supplied = gait.speedMetersPerSecond, supplied.isFinite, supplied > 0 {
            return SpeedEstimate(metersPerSecond: supplied, source: gait.speedSource ?? .overgroundTracked, usesScale: true)
        }
        guard let scale = gait.scale, scale.metersPerPixel.isFinite, scale.metersPerPixel > 0 else {
            return SpeedEstimate(unavailableReasons: [.scaleUncertain, .speedUnknown])
        }
        var travel = 0.0
        var seconds = 0.0
        var passSpeeds: [Double] = []
        var confidences: [Double] = []
        for pass in passes {
            guard let frames = pass.frames(in: series.count),
                  let passStart = series.timestamp(frames.lowerBound), let passEnd = series.timestamp(frames.upperBound) else { continue }
            func isInside(_ index: Int) -> Bool {
                guard let time = series.timestamp(index), series.hipMid(at: index) != nil else { return false }
                return time >= passStart + edgeTrimSeconds && time <= passEnd - edgeTrimSeconds
            }
            guard let first = frames.first(where: isInside), let last = frames.reversed().first(where: isInside),
                  let start = series.hipMid(at: first), let end = series.hipMid(at: last),
                  let startTime = series.timestamp(first), let endTime = series.timestamp(last) else { continue }
            let duration = endTime - startTime
            let distance = (pass.along(end) - pass.along(start)) * scale.metersPerPixel
            // A pass that is too short, or in which the hips move against the pass's direction, is not evidence.
            guard duration >= minimumPassSeconds, distance > 0 else { continue }
            travel += distance
            seconds += duration
            passSpeeds.append(distance / duration)
            let hips: [JointName] = [.leftHip, .rightHip]
            confidences.append((series.confidence(of: hips, at: first).mean + series.confidence(of: hips, at: last).mean) / 2)
        }
        guard seconds > 0, travel > 0 else { return SpeedEstimate(unavailableReasons: [.speedUnknown]) }
        return SpeedEstimate(metersPerSecond: travel / seconds, source: .overgroundTracked, passSpeeds: passSpeeds,
                             keypointConfidence: Stats.mean(confidences) ?? 0, usesScale: true)
    }
}
