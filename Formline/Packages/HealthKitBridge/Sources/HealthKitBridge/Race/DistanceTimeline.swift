import Core
import Foundation

/// Distance covered as a function of time, from the speed series: what turns "drift began 68 minutes in" into
/// "drift began around km 15".
struct DistanceTimeline: Sendable, Equatable {
    /// Sample times, ascending, starting at 0 and ending at the workout duration.
    private let times: [TimeInterval]
    /// Metres covered at each time.
    private let meters: [Double]

    /// Integrates speed over the workout (trapezoid rule; the first and last speeds are held to the ends).
    /// When the workout's own distance is known the curve is scaled to end exactly there, so the last kilometre
    /// of a race is the race distance and not the integral's rounding of it. With no speed samples and a known
    /// distance, an even pace is assumed.
    init?(speed: [TimedSample], duration: TimeInterval, totalMeters: Double?) {
        guard duration > 0, duration.isFinite else { return nil }
        let known = totalMeters.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let samples = speed.filter { $0.t.isFinite && $0.value.isFinite && $0.value >= 0 && $0.t >= 0 && $0.t <= duration }
            .sorted { $0.t < $1.t }
        guard let first = samples.first, let last = samples.last else {
            guard let known else { return nil }
            times = [0, duration]
            meters = [0, known]
            return
        }
        var knotTimes: [TimeInterval] = [0]
        var knotMeters: [Double] = [0]
        var covered = first.value * first.t
        if first.t > 0 {
            knotTimes.append(first.t)
            knotMeters.append(covered)
        }
        for index in 1..<samples.count {
            let previous = samples[index - 1]
            let current = samples[index]
            guard current.t > previous.t else { continue }
            covered += (previous.value + current.value) / 2 * (current.t - previous.t)
            knotTimes.append(current.t)
            knotMeters.append(covered)
        }
        if duration > last.t {
            covered += last.value * (duration - last.t)
            knotTimes.append(duration)
            knotMeters.append(covered)
        }
        guard covered > 0 else { return nil }
        let scale = known.map { $0 / covered } ?? 1
        times = knotTimes
        meters = knotMeters.map { $0 * scale }
    }

    /// Metres covered by the end of the workout.
    var totalMeters: Double { meters.last ?? 0 }

    /// Kilometres covered `time` seconds into the workout (clamped to the workout).
    func kilometers(at time: TimeInterval) -> Double? {
        Interpolation.piecewiseLinear(at: time, xs: times, ys: meters).map { $0 / 1000 }
    }
}
