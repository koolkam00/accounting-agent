import Core
import Foundation

/// One point of a workout route reduced to what grade needs: when, how far from the previous point, and how
/// high. It carries NO coordinates — latitude and longitude never leave the HealthKit adapter.
struct RoutePoint: Sendable, Equatable {
    /// Seconds from workout start.
    var t: TimeInterval
    /// Horizontal metres from the previous point of the route (0 for the first point).
    var stepMeters: Double
    /// Altitude in metres.
    var altitude: Double
    /// Core Location's vertical accuracy in metres; zero or negative means the altitude is invalid.
    var verticalAccuracy: Double
}

/// Route → grade series (spec §4.5, W6: "`HKWorkoutRoute` (for grade)").
///
/// Grade at a moment is the least-squares slope of altitude against distance along the route over the
/// `windowMeters` centred on where the runner was. A window is used because single altitude readings are far
/// too noisy to difference. Where the window holds too few valid points, or the runner hardly moved, no grade
/// is reported — the drift model then treats that stretch as having no grade data.
struct GradeEstimator: Sendable, Equatable {
    /// Length of route each slope is fitted over, metres.
    var windowMeters = 80.0
    /// One grade sample is produced per this many seconds.
    var outputSeconds: TimeInterval = 10
    /// The valid points in a window must span at least this far along the route.
    var minimumSpanMeters = 30.0
    /// …and number at least this many.
    var minimumPoints = 4
    /// Slopes are limited to ± this (0.35 = 35 %); steeper is not running terrain but altitude error.
    var maximumGrade = 0.35
    /// Points whose vertical accuracy is worse than this many metres are not used.
    var maximumVerticalAccuracy = 30.0

    /// Grade as a fraction (0.02 = 2 % uphill), one sample per `outputSeconds`, ascending in time.
    func gradeSamples(from points: [RoutePoint], workoutDuration: TimeInterval) -> [TimedSample] {
        guard workoutDuration > 0, outputSeconds > 0, windowMeters > 0 else { return [] }
        let ordered = points.filter { $0.t.isFinite && $0.stepMeters.isFinite }.sorted { $0.t < $1.t }
        guard ordered.count >= minimumPoints else { return [] }

        // Distance along the route at every point; altitude only where it is valid.
        var times: [TimeInterval] = []
        var distances: [Double] = []
        var validDistances: [Double] = []
        var validAltitudes: [Double] = []
        var covered = 0.0
        for (index, point) in ordered.enumerated() {
            if index > 0 { covered += max(0, point.stepMeters) }
            if let last = times.last, point.t <= last { continue }      // keep times strictly ascending for interpolation
            times.append(point.t)
            distances.append(covered)
            if point.altitude.isFinite, point.verticalAccuracy > 0, point.verticalAccuracy <= maximumVerticalAccuracy {
                validDistances.append(covered)
                validAltitudes.append(point.altitude)
            }
        }
        guard let firstTime = times.first, let lastTime = times.last, validDistances.count >= minimumPoints else { return [] }

        var samples: [TimedSample] = []
        var low = 0
        var high = 0
        let count = Int((workoutDuration / outputSeconds).rounded(.down))
        for index in 0..<max(0, count) {
            let time = (Double(index) + 0.5) * outputSeconds
            guard time >= firstTime, time <= lastTime,
                  let position = Interpolation.piecewiseLinear(at: time, xs: times, ys: distances) else { continue }
            // Positions never decrease with time, so both window edges only move forward.
            while low < validDistances.count, validDistances[low] < position - windowMeters / 2 { low += 1 }
            high = max(high, low)
            while high < validDistances.count, validDistances[high] <= position + windowMeters / 2 { high += 1 }
            guard high - low >= minimumPoints, validDistances[high - 1] - validDistances[low] >= minimumSpanMeters,
                  let slope = Self.slope(x: validDistances[low..<high], y: validAltitudes[low..<high]) else { continue }
            samples.append(TimedSample(t: time, value: min(maximumGrade, max(-maximumGrade, slope))))
        }
        return samples
    }

    /// Least-squares slope of `y` on `x`; `nil` when `x` does not vary.
    private static func slope(x: ArraySlice<Double>, y: ArraySlice<Double>) -> Double? {
        let count = Double(x.count)
        guard count >= 2 else { return nil }
        let meanX = x.reduce(0, +) / count
        let meanY = y.reduce(0, +) / count
        var numerator = 0.0
        var denominator = 0.0
        for (xValue, yValue) in zip(x, y) {
            numerator += (xValue - meanX) * (yValue - meanY)
            denominator += (xValue - meanX) * (xValue - meanX)
        }
        guard denominator > 0 else { return nil }
        let value = numerator / denominator
        return value.isFinite ? value : nil
    }
}
