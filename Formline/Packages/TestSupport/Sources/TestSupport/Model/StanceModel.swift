import Core
import Foundation

/// One foot's ground contact, from initial contact (τ = 0) to toe-off (τ = contactTime).
///
/// **Stance frame:** x forward, y up, metres; the origin is on the ground at the heel's x-position at initial
/// contact. While the foot is planted its contact point (heel, whole sole, then toe) is a FIXED point of this
/// frame — that is the "no slipping" guarantee the kinematic tests check.
///
/// Three phases:
/// 1. **Landing rocker** `0 ..< rockerTime`: heel-first strikes pivot about the heel, toe-first strikes about the
///    toe, pitch `= strikePitch·(1 − τ/rockerTime)³` (C2 into the flat phase). A flat strike has no rocker.
/// 2. **Flat** `rockerTime ... heelOffTime`: the ankle is fixed; the knee angle follows from the hip moving over it.
/// 3. **Toe rocker** `heelOffTime ... contactTime`: the toe is the pivot. Knee flexion follows a prescribed cubic
///    (`kneeCurve`) that continues the flat phase smoothly and ends at the toe-off flexion; the ankle is the
///    intersection of the circle about the hip (leg reach) and the circle about the toe (rigid foot).
struct StanceModel: Sendable, Equatable {
    enum Phase: Sendable, Equatable {
        case landingRocker
        case flat
        case toeRocker
    }

    let leg: LegGeometry
    let foot: FootGeometry
    let pelvis: PelvisPath
    /// Clip time of one initial contact of this foot (fixes the pelvis phase).
    let referenceContactTime: Double
    let contactTime: Double
    /// Heel x − hip x at initial contact (S2 in metres).
    let landingDistance: Double
    /// Sole pitch at initial contact, radians (positive = heel first).
    let strikePitch: Double
    let rockerTime: Double
    let heelOffTime: Double
    /// Knee flexion (radians) over the toe rocker.
    let kneeCurve: HermiteSegment
    let heelWhenFlat: Vector2
    let toePivot: Vector2

    func phase(at elapsed: Double) -> Phase {
        if rockerTime > 0, elapsed < rockerTime { return .landingRocker }
        return elapsed <= heelOffTime ? .flat : .toeRocker
    }

    func hip(at elapsed: Double) -> Vector2 {
        Vector2(x: -landingDistance + pelvis.speed * elapsed, y: pelvis.height(at: referenceContactTime + elapsed))
    }

    func hipVelocity(at elapsed: Double) -> Vector2 {
        pelvis.velocity(at: referenceContactTime + elapsed)
    }

    /// The planted point of the foot at `elapsed`, in the stance frame (heel during a heel-first rocker and the
    /// flat phase, toe otherwise).
    func contactPoint(at elapsed: Double) -> Vector2 {
        switch phase(at: elapsed) {
        case .landingRocker: strikePitch > 0 ? Vector2.zero : toePivot
        case .flat: heelWhenFlat
        case .toeRocker: toePivot
        }
    }

    /// Foot placement in the stance frame. Valid slightly outside `0 ... contactTime` as well (the phase
    /// formulas extrapolate), which the swing uses to take derivatives at the two ends.
    func footPlacement(at elapsed: Double) -> FootPlacement {
        switch phase(at: elapsed) {
        case .landingRocker:
            let remaining = 1 - elapsed / rockerTime
            let pitch = strikePitch * remaining * remaining * remaining
            return strikePitch > 0
                ? foot.placement(heelContact: .zero, pitch: pitch)
                : foot.placement(toe: toePivot, pitch: pitch)
        case .flat:
            return foot.placement(heelContact: heelWhenFlat, pitch: 0)
        case .toeRocker:
            let reach = leg.reach(kneeFlexion: kneeCurve.value(at: elapsed))
            let pitch = Self.toeRockerPitch(hip: hip(at: elapsed), toe: toePivot, reach: reach, foot: foot)?.pitch ?? 0
            return foot.placement(toe: toePivot, pitch: pitch)
        }
    }

    func kneeFlexion(at elapsed: Double) -> Double {
        let offset = footPlacement(at: elapsed).ankle - hip(at: elapsed)
        return leg.kneeFlexion(reach: offset.length)
    }

    /// Largest knee flexion between initial contact and toe-off, radians (S5 for this foot).
    func peakKneeFlexion() -> Double {
        ContinuousSearch.maximum(over: 0...contactTime, samples: 240) { kneeFlexion(at: $0) }.value
    }

    /// Ankle on the toe circle and the hip circle, on the heel side of the toe→hip line.
    /// `nil` when the circles do not meet (the chain cannot span hip → toe with this reach).
    static func toeRockerPitch(hip: Vector2, toe: Vector2, reach: Double, foot: FootGeometry) -> (ankle: Vector2, pitch: Double, margin: Double)? {
        let toHip = hip - toe
        let distance = toHip.length
        let radius = foot.toeToAnkle
        guard distance > 1e-9 else { return nil }
        let along = (radius * radius - reach * reach + distance * distance) / (2 * distance)
        let heightSquared = radius * radius - along * along
        guard heightSquared >= -1e-12 else { return nil }
        let axis = toHip / distance
        let normal = Vector2(x: -axis.y, y: axis.x)
        let ankle = toe + axis * along + normal * max(0, heightSquared).squareRoot()
        let direction = atan2(ankle.y - toe.y, ankle.x - toe.x)
        var pitch = direction - foot.flatToeToAnkleDirection
        if pitch > Double.pi { pitch -= 2 * Double.pi }
        if pitch <= -Double.pi { pitch += 2 * Double.pi }
        return (ankle, pitch, heightSquared)
    }
}
