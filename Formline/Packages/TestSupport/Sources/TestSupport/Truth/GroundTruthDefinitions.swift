import Core
import Foundation

/// THE definitions behind `SyntheticGroundTruth.values` — one function per metric, each quoting the spec row
/// (§4.2) it implements. Everything else in the Truth folder only decides WHEN and over WHICH steps these are
/// evaluated (`GroundTruthMeasurement`).
///
/// **Where they are evaluated.** On the continuous, noise-free model in the model frame: x forward along the
/// direction of travel, y up, metres. So "along travel" is +x, gravity is −y, and nothing here depends on the
/// camera (yaw, roll, scale, pass direction) or on the frame rate. The values are the runner's true mechanics;
/// what a tilted or yawed camera makes of them is the pipeline's problem.
///
/// **Units** are the canonical ones of `MetricID.unit`: degrees of flexion, cm, %LL, ms, percent 0–100, m/s, spm.
///
/// Angles go through `Core.Angles` so the sign conventions are the ones the rest of the app uses.
enum GroundTruthDefinitions {
    /// Gravity and forward in the model frame (y up, x forward).
    static let gravityDown = Vector2(x: 0, y: -1)
    static let forward = Vector2(x: 1, y: 0)

    // MARK: S1

    /// **S1 Cadence (spm)** — spec: "count(IC) ÷ (t_lastIC − t_firstIC) × 60".
    ///
    /// N contacts span N − 1 steps, so the step count used here is the number of INTERVALS between consecutive
    /// contacts; dividing the raw count N by the same time span would overstate cadence by N/(N − 1). Passes are
    /// pooled as (total intervals) ÷ (total time between first and last contact of each pass), because steps
    /// never span two passes. `nil` when no pass holds two contacts.
    static func cadenceSPM(initialContactTimesPerPass: [[Double]]) -> Double? {
        var intervals = 0
        var seconds = 0.0
        for times in initialContactTimesPerPass {
            guard let first = times.min(), let last = times.max(), times.count >= 2, last > first else { continue }
            intervals += times.count - 1
            seconds += last - first
        }
        return seconds > 0 ? Double(intervals) / seconds * 60 : nil
    }

    // MARK: S2

    /// **S2 Foot landing distance** — spec: "x(heel or ankle) − x(hipMid) at IC, along travel. cm and %LL."
    /// The synthetic truth uses the HEEL keypoint. Positive = the heel lands ahead of the hips. Metres.
    static func footLandingDistanceMeters(heel: Vector2, hipMid: Vector2) -> Double {
        (heel - hipMid).dot(forward)
    }

    /// Metres → percent of leg length (leg length = `RunnerProfile.legLengthCm`: override or 0.53 × height).
    static func percentOfLegLength(meters: Double, legLengthMeters: Double) -> Double {
        100 * meters / legLengthMeters
    }

    // MARK: S3

    /// **S3 Shank angle at IC** — spec: "knee→ankle vs gravity; + = ankle ahead". Degrees.
    static func shankAngleDegrees(knee: Vector2, ankle: Vector2) -> Double {
        Angles.angleFromVertical(segment: ankle - knee, gravityDown: gravityDown, forward: forward) ?? 0
    }

    // MARK: S4 / S5

    /// **S4 Knee flexion at IC** — spec: "180° − ∠(hip, knee, ankle)". Degrees, 0 = straight.
    /// **S5 Peak stance knee flexion** is the maximum of this over IC…TO of the same foot.
    static func kneeFlexionDegrees(hip: Vector2, knee: Vector2, ankle: Vector2) -> Double {
        Angles.flexion(hip, vertex: knee, ankle) ?? 0
    }

    // MARK: S6

    /// **S6 Trunk lean** — spec: "mean over stance of hipMid→shoulderMid vs gravity; + = forward".
    /// This is the instantaneous angle in degrees; the measurement averages it over time from IC to TO.
    static func trunkLeanDegrees(hipMid: Vector2, shoulderMid: Vector2) -> Double {
        Angles.angleFromVertical(segment: shoulderMid - hipMid, gravityDown: gravityDown, forward: forward) ?? 0
    }

    // MARK: S7

    /// **S7 Vertical oscillation** — spec: "per-step hipMid peak-to-trough (cm)". A step runs from one initial
    /// contact to the next contact of the other foot. Input and output in the caller's unit; the measurement
    /// passes metres and converts to cm.
    static func verticalOscillation(highestHipMid: Double, lowestHipMid: Double) -> Double {
        highestHipMid - lowestHipMid
    }

    /// **S7 Vertical ratio (%)** — spec: "ratio = VO ÷ step length × 100".
    static func verticalRatioPercent(verticalOscillationCm: Double, stepLengthCm: Double) -> Double {
        100 * verticalOscillationCm / stepLengthCm
    }

    // MARK: S8

    /// **S8 Ground contact time (ms)** — spec: "TO − IC".
    static func groundContactTimeMs(initialContact: Double, toeOff: Double) -> Double {
        (toeOff - initialContact) * 1000
    }

    /// **S8 Duty factor (%)** — spec: "stance ÷ stride time", as a percentage. Stride time is the time between
    /// two consecutive initial contacts of the SAME foot.
    static func dutyFactorPercent(contactSeconds: Double, strideSeconds: Double) -> Double {
        100 * contactSeconds / strideSeconds
    }

    // MARK: S9

    /// Heel→toe line against the ground line, degrees: positive when the toe is HIGHER than the heel (the foot is
    /// pitched up, as in a heel-first landing), negative when the heel is higher. The toe is the big-toe keypoint.
    static func footAngleDegrees(heel: Vector2, bigToe: Vector2) -> Double {
        let line = bigToe - heel
        return Angles.degrees(fromRadians: atan2(-line.dot(gravityDown), line.dot(forward)))
    }

    /// **S9 Foot strike angle** — spec: "heel→toe vs the ground line at IC, minus the standing angle".
    static func footStrikeAngleDegrees(angleAtContact: Double, standingAngle: Double) -> Double {
        angleAtContact - standingAngle
    }

    /// **S9 pattern** — spec: "RFS > 8°, MFS −1.6…8°, FFS < −1.6°". Both boundary values count as midfoot.
    static func footStrikePattern(strikeAngleDegrees: Double) -> FootStrikePattern {
        if strikeAngleDegrees > 8 { return .rearfoot }
        if strikeAngleDegrees < -1.6 { return .forefoot }
        return .midfoot
    }

    // MARK: S11

    /// **S11 Speed (m/s)** — spec: "overground: hipMid travel ÷ time (scaled); treadmill: entered belt speed".
    static func speedMetersPerSecond(hipMidTravelMeters: Double, seconds: Double) -> Double {
        hipMidTravelMeters / seconds
    }

    /// **S11 Step length (cm)** — spec: "Step length = speed ÷ (cadence/60)".
    static func stepLengthCm(speedMetersPerSecond: Double, cadenceSPM: Double) -> Double {
        100 * speedMetersPerSecond / (cadenceSPM / 60)
    }
}
