import Foundation

/// How fast the synthetic runner intends to go over a workout, before hills and small pace wander are applied.
public enum SpeedProfile: Sendable, Equatable {
    /// One pace from start to finish.
    case steady(metersPerSecond: Double)
    /// A straight-line change of pace from the first second to the last (a progression run when `end > start`).
    case progressive(start: Double, end: Double)
    /// Warm-up, repeats of fast running with recoveries, then easy running to the end.
    case intervals(IntervalSession)

    /// Intended speed in m/s at `time` seconds into a workout lasting `duration` seconds.
    public func targetSpeed(at time: TimeInterval, duration: TimeInterval) -> Double {
        switch self {
        case .steady(let speed):
            return speed
        case .progressive(let start, let end):
            guard duration > 0 else { return start }
            let fraction = min(1, max(0, time / duration))
            return start + (end - start) * fraction
        case .intervals(let session):
            return session.targetSpeed(at: time)
        }
    }

    /// Speed at the very start, used to initialise the simulation.
    var initialSpeed: Double { targetSpeed(at: 0, duration: 1) }

    /// The slowest and fastest intended speeds.
    var speedRange: ClosedRange<Double> {
        switch self {
        case .steady(let speed): return speed...speed
        case .progressive(let start, let end): return min(start, end)...max(start, end)
        case .intervals(let session): return min(session.easySpeed, session.fastSpeed)...max(session.easySpeed, session.fastSpeed)
        }
    }
}

/// An interval session: easy warm-up, `repeats` × (fast, recovery), then easy running until the workout ends.
public struct IntervalSession: Sendable, Equatable {
    /// Easy running before the first repeat, seconds.
    public var warmupSeconds: TimeInterval
    /// Pace of the warm-up, the recoveries and the cool-down, m/s.
    public var easySpeed: Double
    /// Pace of the repeats, m/s.
    public var fastSpeed: Double
    /// Length of one repeat, seconds.
    public var fastSeconds: TimeInterval
    /// Easy running after each repeat, seconds.
    public var recoverySeconds: TimeInterval
    /// Number of repeats; whatever time is left afterwards is run at `easySpeed`.
    public var repeats: Int

    /// Creates an interval session.
    public init(warmupSeconds: TimeInterval = 600, easySpeed: Double = 3.0, fastSpeed: Double = 4.5,
                fastSeconds: TimeInterval = 180, recoverySeconds: TimeInterval = 120, repeats: Int = 6) {
        self.warmupSeconds = warmupSeconds
        self.easySpeed = easySpeed
        self.fastSpeed = fastSpeed
        self.fastSeconds = fastSeconds
        self.recoverySeconds = recoverySeconds
        self.repeats = repeats
    }

    /// Intended speed at `time` seconds from the start.
    public func targetSpeed(at time: TimeInterval) -> Double {
        let cycle = fastSeconds + recoverySeconds
        guard time >= warmupSeconds, cycle > 0, repeats > 0 else { return easySpeed }
        let sinceWarmup = time - warmupSeconds
        let index = (sinceWarmup / cycle).rounded(.down)
        guard index < Double(repeats) else { return easySpeed }
        let withinCycle = sinceWarmup - index * cycle
        return withinCycle < fastSeconds ? fastSpeed : easySpeed
    }
}

/// The ground under the synthetic runner. Decides whether a route (and so a grade series) exists at all.
public enum Terrain: Sendable, Equatable {
    /// No route was recorded (indoor run, or location off): the workout has NO grade samples.
    case noRoute
    /// A recorded route on level ground: grade samples exist and are zero apart from measurement noise.
    case flat
    /// Rolling hills: grade swings between about ±`amplitude` (a fraction, 0.03 = 3 %) with the given wavelength,
    /// plus a smaller, shorter ripple. The mean grade over a full wavelength is zero.
    case rolling(amplitude: Double, wavelengthMeters: Double)

    /// True when the workout has a route.
    public var hasRoute: Bool { self != .noRoute }

    /// True grade (fraction) after `distance` metres.
    public func grade(atDistance distance: Double) -> Double {
        switch self {
        case .noRoute, .flat:
            return 0
        case .rolling(let amplitude, let wavelength):
            guard wavelength > 0 else { return 0 }
            let main = Self.wave(distance / wavelength)
            let ripple = Self.wave(distance / (wavelength * 0.37) + 0.25)
            return amplitude * (main + 0.4 * ripple) / 1.4
        }
    }

    /// A smooth wave with period 1 and range −1…1 built from two parabolas (within 6 % of a sine).
    /// Only exact arithmetic is used, so hills are bit-identical on every platform (no libm `sin`).
    static func wave(_ x: Double) -> Double {
        let phase = x - x.rounded(.down)
        if phase < 0.5 { return 16 * phase * (0.5 - phase) }
        return -16 * (phase - 0.5) * (1 - phase)
    }
}
