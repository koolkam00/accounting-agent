import Core
import Foundation

/// When each foot touches down and lifts off. Times are seconds on the clip clock; the gait is exactly periodic
/// with period `strideTime`, and the pattern extends to negative times.
struct GaitTiming: Sendable, Equatable {
    let stepTime: Double
    let strideTime: Double
    private let leftContactTime: Double
    private let rightContactTime: Double
    private let leftReferenceContact: Double
    private let rightReferenceContact: Double
    /// A mid-stance instant of the left foot. Mid-stances of both feet are exactly one step apart, which keeps
    /// the pelvis lowest at every mid-stance even when the two contact times differ.
    let midStanceReference: Double

    /// - Parameters:
    ///   - phaseOffset: where in the stride the clip starts (0…1); the first left contact is at `phaseOffset × stride`.
    init(cadenceSPM: Double, leftContactTime: Double, rightContactTime: Double, phaseOffset: Double) {
        stepTime = 60 / cadenceSPM
        strideTime = 2 * stepTime
        self.leftContactTime = leftContactTime
        self.rightContactTime = rightContactTime
        let fraction = phaseOffset - phaseOffset.rounded(.down)
        leftReferenceContact = fraction * strideTime
        midStanceReference = leftReferenceContact + leftContactTime / 2
        rightReferenceContact = midStanceReference + stepTime - rightContactTime / 2
    }

    /// Times closer than this to an event count as the event itself (floating-point slack, 1 picosecond).
    static let eventTolerance = 1e-12

    func contactTime(_ side: BodySide) -> Double { side == .left ? leftContactTime : rightContactTime }
    var meanContactTime: Double { (leftContactTime + rightContactTime) / 2 }
    func swingTime(_ side: BodySide) -> Double { strideTime - contactTime(side) }

    /// Time of the `index`-th initial contact of a side (index may be negative).
    func initialContact(_ side: BodySide, index: Int) -> Double {
        (side == .left ? leftReferenceContact : rightReferenceContact) + Double(index) * strideTime
    }

    func toeOff(_ side: BodySide, index: Int) -> Double {
        initialContact(side, index: index) + contactTime(side)
    }

    /// The stride that contains `time` for a side and the time elapsed since its initial contact (`0 ..< stride`).
    func stride(_ side: BodySide, at time: Double) -> (index: Int, elapsed: Double) {
        let reference = side == .left ? leftReferenceContact : rightReferenceContact
        var index = Int(((time - reference) / strideTime).rounded(.down))
        var elapsed = time - (reference + Double(index) * strideTime)
        // An instant that is a contact time up to rounding belongs to the stride that starts there.
        if strideTime - elapsed < Self.eventTolerance {
            index += 1
            elapsed = 0
        }
        return (index, min(max(elapsed, 0), strideTime))
    }

    /// Shortest gap between one foot leaving the ground and the other touching down. Positive = a flight phase.
    var flightTime: Double {
        stepTime - (leftContactTime + rightContactTime) / 2
    }
}

/// Pelvis (hipMid) trajectory: constant forward speed, and a smooth periodic height at step frequency that is
/// lowest at mid-stance and highest half a step later (mid-flight).
///
/// `height(t) = mean − (VO/2)·cos Φ`, `Φ = p + κ·sin p`, `p = 2π·(t − midStance)/stepTime`.
/// The warp `κ` (|κ| < 1) keeps the peak-to-trough range exactly `VO` and the extremes where they are, but moves
/// height between the flanks: `κ > 0` gives a sharper trough and a flatter, more ballistic-looking peak, so the
/// pelvis is higher at initial contact and drops further into mid-stance. It is the one free parameter used to
/// steer peak stance knee flexion (S5) without touching S4, S2 or vertical oscillation.
struct PelvisPath: Sendable, Equatable {
    let speed: Double
    let stepTime: Double
    let midStanceReference: Double
    let meanHeight: Double
    /// Half the vertical oscillation, metres.
    let amplitude: Double
    let warp: Double

    private func phase(at time: Double) -> Double {
        2 * Double.pi * (time - midStanceReference) / stepTime
    }

    static func warpedPhase(_ phase: Double, warp: Double) -> Double { phase + warp * sin(phase) }

    func height(at time: Double) -> Double {
        meanHeight - amplitude * cos(Self.warpedPhase(phase(at: time), warp: warp))
    }

    func verticalVelocity(at time: Double) -> Double {
        let p = phase(at: time)
        return amplitude * sin(Self.warpedPhase(p, warp: warp)) * (1 + warp * cos(p)) * 2 * Double.pi / stepTime
    }

    /// Forward position in the model frame (the pelvis is at x = 0 at t = 0).
    func forward(at time: Double) -> Double { speed * time }

    func position(at time: Double) -> Vector2 { Vector2(x: forward(at: time), y: height(at: time)) }
    func velocity(at time: Double) -> Vector2 { Vector2(x: speed, y: verticalVelocity(at: time)) }

    /// `height − meanHeight` at a phase offset (seconds) from mid-stance, for a given warp. Used while solving.
    static func relativeHeight(secondsFromMidStance: Double, stepTime: Double, amplitude: Double, warp: Double) -> Double {
        -amplitude * cos(warpedPhase(2 * Double.pi * secondsFromMidStance / stepTime, warp: warp))
    }
}
