import Core
import Foundation

/// The continuous, noise-free runner: a forward-kinematic figure in the sagittal plane whose pose is defined for
/// every instant, not only at frames.
///
/// **Model frame:** x forward along the direction of travel, y up, metres, ground at y = 0. The pelvis is at
/// x = `speed × t` (overground). A treadmill clip is the same motion seen from the belt-free frame: the projection
/// subtracts `speed × t`, so the pelvis stays put and a planted foot moves backward at exactly belt speed.
struct SagittalRunnerModel: Sendable, Equatable {
    let dimensions: BodyDimensions
    let timing: GaitTiming
    let pelvis: PelvisPath
    let upperBody: UpperBodyModel
    private let leftStance: StanceModel
    private let rightStance: StanceModel
    private let leftSwing: SwingModel
    private let rightSwing: SwingModel

    func stance(_ side: BodySide) -> StanceModel { side == .left ? leftStance : rightStance }
    func swing(_ side: BodySide) -> SwingModel { side == .left ? leftSwing : rightSwing }

    // MARK: Pose

    func leg(_ side: BodySide, at time: Double) -> LegPose {
        let stance = stance(side)
        let stride = timing.stride(side, at: time)
        let hip = pelvis.position(at: time)
        if stride.elapsed <= stance.contactTime + GaitTiming.eventTolerance {
            // World x of the stance frame's origin: where the heel met the ground for this stride.
            let origin = Vector2(x: pelvis.forward(at: timing.initialContact(side, index: stride.index)) + stance.landingDistance, y: 0)
            let local = stance.footPlacement(at: stride.elapsed)
            let foot = FootPlacement(heelContact: local.heelContact + origin, heel: local.heel + origin, bigToe: local.bigToe + origin,
                                     smallToe: local.smallToe + origin, ankle: local.ankle + origin, pitch: local.pitch)
            return LegPose(hip: hip, knee: dimensions.leg.knee(hip: hip, ankle: foot.ankle), foot: foot,
                           contactPoint: stance.contactPoint(at: stride.elapsed) + origin)
        }
        let joints = swing(side).legJoints(hip: hip, at: stride.elapsed - stance.contactTime)
        return LegPose(hip: hip, knee: joints.knee, foot: joints.foot, contactPoint: nil)
    }

    func shoulderMid(at time: Double) -> Vector2 {
        upperBody.shoulderMid(pelvis: pelvis.position(at: time), at: time)
    }

    func pose(at time: Double) -> SagittalPose {
        let hip = pelvis.position(at: time)
        let upper = upperBody.pose(pelvis: hip, at: time)
        return SagittalPose(time: time, pelvis: hip, shoulderMid: upper.shoulderMid, neck: upper.neck, nose: upper.nose,
                            eye: upper.eye, ear: upper.ear, leftLeg: leg(.left, at: time), rightLeg: leg(.right, at: time),
                            leftArm: upper.leftArm, rightArm: upper.rightArm)
    }

    /// Knee flexion in degrees (0 = straight), from the joint positions.
    func kneeFlexionDegrees(_ side: BodySide, at time: Double) -> Double {
        let pose = leg(side, at: time)
        return GroundTruthDefinitions.kneeFlexionDegrees(hip: pose.hip, knee: pose.knee, ankle: pose.ankle)
    }

    // MARK: Construction

    init(parameters: SagittalRunnerParameters, tuning: GaitTuning = .standard) throws {
        let dimensions = parameters.dimensions
        let leg = dimensions.leg
        let foot = dimensions.foot(heelKeypointLift: parameters.heelKeypointLift)
        let timing = GaitTiming(cadenceSPM: parameters.cadenceSPM, leftContactTime: parameters.contactTime(.left),
                                rightContactTime: parameters.contactTime(.right), phaseOffset: parameters.stridePhaseOffset)
        guard timing.flightTime > 0.004 else {
            throw SyntheticRunnerError.infeasibleKinematics(
                "contact time (\(Int((timing.meanContactTime * 1000).rounded())) ms) leaves no flight phase at this cadence (step time \(Int((timing.stepTime * 1000).rounded())) ms)")
        }
        let amplitude = parameters.verticalOscillation / 2
        let meanContact = timing.meanContactTime
        let meanLanding = (parameters.landingDistance(.left) + parameters.landingDistance(.right)) / 2
        let hipHeightAtContact = try StanceModel.hipHeightAtContact(
            leg: leg, foot: foot, landingDistance: meanLanding, strikePitch: parameters.strikePitch, kneeFlexion: parameters.kneeFlexionAtContact)

        // The pelvis path for a given warp: its mean height is fixed by the knee flexion wanted at contact.
        func pelvisPath(warp: Double) -> PelvisPath {
            let relative = PelvisPath.relativeHeight(secondsFromMidStance: -meanContact / 2, stepTime: timing.stepTime, amplitude: amplitude, warp: warp)
            return PelvisPath(speed: parameters.speed, stepTime: timing.stepTime, midStanceReference: timing.midStanceReference,
                              meanHeight: hipHeightAtContact - relative, amplitude: amplitude, warp: warp)
        }
        func referenceStance(warp: Double) throws -> StanceModel {
            let request = StanceModel.Request(referenceContactTime: timing.midStanceReference - meanContact / 2, contactTime: meanContact,
                                              landingDistance: meanLanding, strikePitch: parameters.strikePitch)
            return try StanceModel.make(leg: leg, foot: foot, pelvis: pelvisPath(warp: warp), request: request, tuning: tuning)
        }
        let warp = try Self.solveWarp(target: parameters.peakStanceKneeFlexion, range: tuning.warpRange) { try referenceStance(warp: $0).peakKneeFlexion() }
        let pelvis = pelvisPath(warp: warp)

        func stance(_ side: BodySide) throws -> StanceModel {
            let request = StanceModel.Request(referenceContactTime: timing.initialContact(side, index: 0), contactTime: timing.contactTime(side),
                                              landingDistance: parameters.landingDistance(side), strikePitch: parameters.strikePitch)
            return try StanceModel.make(leg: leg, foot: foot, pelvis: pelvis, request: request, tuning: tuning)
        }
        let left = try stance(.left)
        let right = try stance(.right)
        self.dimensions = dimensions
        self.timing = timing
        self.pelvis = pelvis
        leftStance = left
        rightStance = right
        leftSwing = SwingModel.makeClearing(stance: left, pelvis: pelvis, duration: timing.swingTime(.left), speed: parameters.speed, tuning: tuning)
        rightSwing = SwingModel.makeClearing(stance: right, pelvis: pelvis, duration: timing.swingTime(.right), speed: parameters.speed, tuning: tuning)
        upperBody = UpperBodyModel(dimensions: dimensions, timing: timing, trunkLean: parameters.trunkLean,
                                   trunkLeanOscillation: parameters.trunkLeanOscillation, elbowAngle: parameters.elbowAngle,
                                   elbowAngleRange: parameters.elbowAngleRange, armSwing: parameters.armSwing)
        try validate(tuning: tuning)
    }

    /// Finds the pelvis warp whose peak stance knee flexion matches `target` (bisection; the peak grows with the
    /// warp). When the target is outside what the allowed warp range can produce, the nearest end is used: targets
    /// are approximate, ground truth reports what was achieved.
    private static func solveWarp(target: Double, range: ClosedRange<Double>, peak: (Double) throws -> Double) throws -> Double {
        let neutral = try peak(0)          // an infeasible neutral gait is a configuration error: let it throw
        let tolerance = 0.005 * Double.pi / 180
        if abs(neutral - target) <= tolerance { return 0 }
        var near = 0.0
        var far = target > neutral ? range.upperBound : range.lowerBound
        var farPeak: Double?
        for _ in 0..<8 {
            if let value = try? peak(far) {
                farPeak = value
                break
            }
            far = (near + far) / 2
        }
        guard let reachable = farPeak else { return 0 }
        if (target > neutral && reachable <= target) || (target < neutral && reachable >= target) { return far }
        for _ in 0..<48 {
            let middle = (near + far) / 2
            guard let value = try? peak(middle) else {
                far = middle
                continue
            }
            if abs(value - target) <= tolerance { return middle }
            if (value < target) == (target > neutral) { near = middle } else { far = middle }
        }
        return (near + far) / 2
    }

    /// Samples one stride per foot and refuses a gait that leaves the leg's reach, the knee's range, or the ground.
    private func validate(tuning: GaitTuning) throws {
        let samples = 480
        for side in BodySide.allCases {
            let start = timing.initialContact(side, index: 0)
            for index in 0..<samples {
                let time = start + timing.strideTime * Double(index) / Double(samples)
                let pose = leg(side, at: time)
                let reach = (pose.ankle - pose.hip).length
                guard reach <= dimensions.leg.maxReach else {
                    throw SyntheticRunnerError.infeasibleKinematics("the \(side.rawValue) leg would have to stretch beyond its length")
                }
                let flexion = dimensions.leg.kneeFlexion(reach: reach) * 180 / Double.pi
                guard flexion >= 0, flexion <= 140 else {
                    throw SyntheticRunnerError.infeasibleKinematics("\(side.rawValue) knee flexion would leave 0…140°")
                }
                let lowest = min(pose.foot.heelContact.y, pose.foot.bigToe.y, pose.foot.smallToe.y)
                guard lowest >= -tuning.clearanceTolerance else {
                    throw SyntheticRunnerError.infeasibleKinematics(
                        "the \(side.rawValue) foot would pass \(String((-lowest * 10000).rounded() / 10)) mm below the ground \(pose.isOnGround ? "during stance" : "during swing")")
                }
            }
        }
    }
}

/// Model-level inputs in SI units and radians, derived from `SyntheticRunnerConfig`.
struct SagittalRunnerParameters: Sendable, Equatable {
    var dimensions: BodyDimensions
    var speed: Double
    var cadenceSPM: Double
    var meanContactTime: Double
    /// Left minus right, seconds.
    var contactTimeAsymmetry: Double
    var kneeFlexionAtContact: Double
    var peakStanceKneeFlexion: Double
    var verticalOscillation: Double
    var strikePitch: Double
    var meanLandingDistance: Double
    /// Left minus right, metres.
    var landingDistanceAsymmetry: Double
    var trunkLean: Double
    var trunkLeanOscillation: Double
    var elbowAngle: Double
    var elbowAngleRange: Double
    var armSwing: Double
    var heelKeypointLift: Double
    var stridePhaseOffset: Double

    func contactTime(_ side: BodySide) -> Double {
        meanContactTime + (side == .left ? 0.5 : -0.5) * contactTimeAsymmetry
    }

    func landingDistance(_ side: BodySide) -> Double {
        meanLandingDistance + (side == .left ? 0.5 : -0.5) * landingDistanceAsymmetry
    }
}
