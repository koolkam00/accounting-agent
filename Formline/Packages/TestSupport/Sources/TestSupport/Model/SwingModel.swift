import Core
import Foundation

/// One foot's swing, from toe-off (σ = 0) to its next initial contact (σ = duration).
///
/// The swing leg is described in polar coordinates about the moving hip, which makes inverse kinematics trivially
/// feasible: `reach` (hip→ankle distance) never exceeds the larger of its two end values plus a bounded buffer,
/// so the knee angle always exists. Three C1 curves are prescribed:
/// - `reach`: shortens to the mid-swing fold (heel recovery) and extends again for landing;
/// - `legAngle`: the hip→ankle line swings from behind the hip to ahead of it, with a short retraction before contact;
/// - `ankleAngle`: sole pitch relative to the shank (dorsiflexion positive), from push-off to the landing attitude.
///
/// Each curve starts with the value AND time derivative of the stance model at toe-off and ends with those at
/// initial contact, so every joint is C1 across both transitions. In particular the landing point of the foot
/// arrives with exactly zero velocity over the ground.
struct SwingModel: Sendable, Equatable {
    struct PolarState: Sendable, Equatable {
        var reach: Double
        var legAngle: Double
        var ankleAngle: Double
    }

    let leg: LegGeometry
    let foot: FootGeometry
    let duration: Double
    let reach: PiecewiseHermite
    let legAngle: PiecewiseHermite
    let ankleAngle: PiecewiseHermite

    /// Leg joints for a hip position, `elapsed` seconds after toe-off.
    func legJoints(hip: Vector2, at elapsed: Double) -> (knee: Vector2, foot: FootPlacement) {
        let ankle = LegGeometry.ankle(hip: hip, reach: reach.value(at: elapsed), angle: legAngle.value(at: elapsed))
        let knee = leg.knee(hip: hip, ankle: ankle)
        let pitch = LegGeometry.shankAngle(knee: knee, ankle: ankle) + ankleAngle.value(at: elapsed)
        return (knee, foot.placement(ankle: ankle, pitch: pitch))
    }

    /// Polar description of a stance instant, used to match the swing to the stance at both ends.
    static func polarState(of stance: StanceModel, at elapsed: Double) -> PolarState {
        let hip = stance.hip(at: elapsed)
        let placement = stance.footPlacement(at: elapsed)
        let polar = LegGeometry.polar(hip: hip, ankle: placement.ankle)
        let knee = stance.leg.knee(hip: hip, ankle: placement.ankle)
        let shank = LegGeometry.shankAngle(knee: knee, ankle: placement.ankle)
        return PolarState(reach: polar.reach, legAngle: polar.angle, ankleAngle: placement.pitch - shank)
    }

    /// Value and time derivative (central difference; the stance formulas extrapolate smoothly past both ends).
    private static func endStates(of stance: StanceModel, at elapsed: Double) -> (reach: PiecewiseHermite.EndState, legAngle: PiecewiseHermite.EndState, ankleAngle: PiecewiseHermite.EndState) {
        let h = 1e-5
        let centre = polarState(of: stance, at: elapsed)
        let before = polarState(of: stance, at: elapsed - h)
        let after = polarState(of: stance, at: elapsed + h)
        return (
            PiecewiseHermite.EndState(value: centre.reach, slope: (after.reach - before.reach) / (2 * h)),
            PiecewiseHermite.EndState(value: centre.legAngle, slope: (after.legAngle - before.legAngle) / (2 * h)),
            PiecewiseHermite.EndState(value: centre.ankleAngle, slope: (after.ankleAngle - before.ankleAngle) / (2 * h))
        )
    }

    /// How the swing leg is shaped between its two fixed ends.
    struct Shape: Sendable, Equatable {
        /// Share of the swing at which the leg is folded most (peak knee flexion).
        var foldShare: Double
        /// How long the hip→ankle line keeps trailing backward after toe-off before it swings forward, seconds.
        var trailTime: Double
    }

    /// Builds the swing that joins `stance` (this foot's toe-off) to the same foot's next initial contact.
    static func make(stance: StanceModel, duration: Double, speed: Double, shape: Shape, tuning: GaitTuning) -> SwingModel {
        let leg = stance.leg
        let start = endStates(of: stance, at: stance.contactTime)
        let end = endStates(of: stance, at: 0)
        let reachLimit = tuning.reachLimitShare * leg.maxReach
        typealias Buffer = PiecewiseHermite.Buffer

        let fold = min(leg.reach(kneeFlexion: tuning.swingKneeFlexion(speed: speed)),
                       min(start.reach.value, end.reach.value) - 0.03)
        let reach = PiecewiseHermite.buffered(
            start: start.reach, end: end.reach, duration: duration,
            interior: [(time: shape.foldShare * duration, value: fold)],
            startBuffer: Buffer(maxExcess: max(0, 0.5 * (reachLimit - start.reach.value)), nominalTime: tuning.swingBufferTime),
            endBuffer: Buffer(maxExcess: max(0, 0.5 * (reachLimit - end.reach.value)), nominalTime: tuning.swingBufferTime))
        let legAngle = PiecewiseHermite.buffered(
            start: start.legAngle, end: end.legAngle, duration: duration, interior: [],
            startBuffer: Buffer(maxExcess: 0.30, nominalTime: shape.trailTime),
            endBuffer: Buffer(maxExcess: 0.15, nominalTime: tuning.swingBufferTime))
        // The ankle is dorsiflexed for the second half of the swing so the toes clear the ground, whatever the
        // landing attitude; the foot only turns to that attitude in the last instants.
        let carried = max(end.ankleAngle.value + tuning.swingDorsiflexionMargin, tuning.minimumSwingDorsiflexion)
        let ankleAngle = PiecewiseHermite.buffered(
            start: start.ankleAngle, end: end.ankleAngle, duration: duration,
            interior: [(time: tuning.dorsiflexedByShare * duration, value: carried)],
            startBuffer: Buffer(maxExcess: 0.05, nominalTime: tuning.swingBufferTime),
            endBuffer: Buffer(maxExcess: 0.08, nominalTime: tuning.swingBufferTime))
        return SwingModel(leg: leg, foot: stance.foot, duration: duration, reach: reach, legAngle: legAngle, ankleAngle: ankleAngle)
    }

    /// Lowest point of the foot's sole over the swing, metres (negative = it would pass through the ground).
    func lowestClearance(pelvis: PelvisPath, toeOffTime: Double, samples: Int) -> Double {
        var lowest = Double.infinity
        for index in 0...samples {
            let elapsed = duration * Double(index) / Double(samples)
            let placement = legJoints(hip: pelvis.position(at: toeOffTime + elapsed), at: elapsed).foot
            lowest = min(lowest, placement.heelContact.y, placement.bigToe.y, placement.smallToe.y)
        }
        return lowest
    }

    /// Tries progressively stronger heel-recovery shapes and returns the first whose foot stays above the ground
    /// (or the best one found; the model's final validation then reports the failure).
    static func makeClearing(stance: StanceModel, pelvis: PelvisPath, duration: Double, speed: Double, tuning: GaitTuning) -> SwingModel {
        var best: (swing: SwingModel, clearance: Double)?
        let toeOffTime = stance.referenceContactTime + stance.contactTime
        for shape in tuning.swingShapes {
            let candidate = make(stance: stance, duration: duration, speed: speed, shape: shape, tuning: tuning)
            let clearance = candidate.lowestClearance(pelvis: pelvis, toeOffTime: toeOffTime, samples: 240)
            if clearance >= -1e-6 { return candidate }
            if clearance > (best?.clearance ?? -Double.infinity) { best = (candidate, clearance) }
        }
        return best?.swing ?? make(stance: stance, duration: duration, speed: speed, shape: tuning.swingShapes[0], tuning: tuning)
    }
}
