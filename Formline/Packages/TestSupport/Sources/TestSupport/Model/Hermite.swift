import Foundation

/// One cubic Hermite segment: matches a value and a slope at both ends of `[t0, t1]`.
/// Evaluating outside the interval extrapolates the same cubic (used for finite differences at the ends).
struct HermiteSegment: Sendable, Equatable {
    let t0: Double
    let t1: Double
    let p0: Double
    let v0: Double
    let p1: Double
    let v1: Double

    private var span: Double { t1 - t0 }

    func value(at t: Double) -> Double {
        let s = (t - t0) / span
        let s2 = s * s
        let s3 = s2 * s
        let h00 = 2 * s3 - 3 * s2 + 1
        let h10 = s3 - 2 * s2 + s
        let h01 = -2 * s3 + 3 * s2
        let h11 = s3 - s2
        return h00 * p0 + h10 * span * v0 + h01 * p1 + h11 * span * v1
    }

    func derivative(at t: Double) -> Double {
        let s = (t - t0) / span
        let s2 = s * s
        let d00 = 6 * s2 - 6 * s
        let d10 = 3 * s2 - 4 * s + 1
        let d01 = -6 * s2 + 6 * s
        let d11 = 3 * s2 - 2 * s
        return (d00 * p0 + d01 * p1) / span + d10 * v0 + d11 * v1
    }
}

/// A C1 curve made of cubic Hermite segments that share their end values and slopes.
struct PiecewiseHermite: Sendable, Equatable {
    struct Knot: Sendable, Equatable {
        var time: Double
        var value: Double
        var slope: Double
    }

    let segments: [HermiteSegment]

    /// - Precondition: at least two knots with strictly increasing times (callers build them that way).
    init(knots: [Knot]) {
        var built: [HermiteSegment] = []
        built.reserveCapacity(max(0, knots.count - 1))
        for index in 1..<max(1, knots.count) {
            let a = knots[index - 1]
            let b = knots[index]
            built.append(HermiteSegment(t0: a.time, t1: b.time, p0: a.value, v0: a.slope, p1: b.value, v1: b.slope))
        }
        segments = built
    }

    private func segment(for t: Double) -> HermiteSegment? {
        guard var chosen = segments.first else { return nil }
        for candidate in segments where t >= candidate.t0 { chosen = candidate }
        return chosen
    }

    func value(at t: Double) -> Double { segment(for: t)?.value(at: t) ?? 0 }
    func derivative(at t: Double) -> Double { segment(for: t)?.derivative(at: t) ?? 0 }
}

extension PiecewiseHermite {
    /// A value and its time derivative at one end of a curve.
    struct EndState: Sendable, Equatable {
        var value: Double
        var slope: Double
    }

    /// How far and for how long a curve may run past an end value when its end slope points the "wrong" way.
    struct Buffer: Sendable, Equatable {
        var maxExcess: Double
        var nominalTime: Double
    }

    /// Builds a C1 curve over `[0, duration]` that leaves `start` and arrives at `end` with the given slopes and
    /// passes through `interior` rest points (zero slope) in between.
    ///
    /// A plain Hermite segment between a rest point and an end with a steep slope overshoots by an uncontrolled
    /// amount. Instead every end is joined to its neighbouring rest value `q` by an EXACT PARABOLA:
    /// - slope pointing from `q` towards the end value ("natural"): the curve holds `q`, then follows the parabola
    ///   that reaches the end value with the end slope (duration `2·|Δ|/|slope|`); if that is longer than the time
    ///   available, the slope is gentle and one ordinary Hermite segment is monotone anyway;
    /// - slope pointing the other way: a "buffer" rest point `end ± excess` is inserted first, with
    ///   `excess = min(buffer.maxExcess, |slope|·buffer.nominalTime/2)`, and the parabola joins it to the end.
    ///
    /// Every piece is therefore monotone, and the curve never leaves `[min, max]` of its knots. This is what keeps
    /// the swing leg inside its reach by construction.
    static func buffered(start: EndState, end: EndState, duration: Double,
                         interior: [(time: Double, value: Double)],
                         startBuffer: Buffer, endBuffer: Buffer) -> PiecewiseHermite {
        var knots: [Knot] = [Knot(time: 0, value: start.value, slope: start.slope)]
        let firstTarget = interior.first?.value ?? end.value
        let lastTarget = interior.last?.value ?? start.value
        let startLimit = 0.45 * (interior.first?.time ?? duration)
        let endLimit = 0.45 * (duration - (interior.last?.time ?? 0))

        if let knot = parabolaKnot(value: start.value, slope: start.slope, neighbour: firstTarget, buffer: startBuffer, limit: startLimit) {
            knots.append(Knot(time: knot.time, value: knot.value, slope: 0))
        }
        for point in interior {
            knots.append(Knot(time: point.time, value: point.value, slope: 0))
        }
        // Time-reversed, an arrival with slope v is a departure with slope −v.
        if let knot = parabolaKnot(value: end.value, slope: -end.slope, neighbour: lastTarget, buffer: endBuffer, limit: endLimit) {
            knots.append(Knot(time: duration - knot.time, value: knot.value, slope: 0))
        }
        knots.append(Knot(time: duration, value: end.value, slope: end.slope))
        return PiecewiseHermite(knots: knots)
    }

    /// The rest point that a parabola leaving `value` with `slope` reaches, as (time after departure, value).
    /// `nil` when no extra knot is needed (zero slope, or a gentle natural slope).
    private static func parabolaKnot(value: Double, slope: Double, neighbour: Double, buffer: Buffer,
                                     limit: Double) -> (time: Double, value: Double)? {
        guard slope != 0, limit > 0 else { return nil }
        let speed = abs(slope)
        let direction: Double = slope > 0 ? 1 : -1
        let gap = (neighbour - value) * direction        // > 0: the slope heads towards the neighbouring rest value
        if gap > 0 {
            let time = 2 * gap / speed
            return time < limit ? (time, neighbour) : nil
        }
        guard buffer.maxExcess > 0 else { return nil }
        var excess = min(buffer.maxExcess, speed * buffer.nominalTime / 2)
        var time = 2 * excess / speed
        if time > limit {
            time = limit
            excess = speed * time / 2
        }
        return time > 0 ? (time, value + direction * excess) : nil
    }
}
