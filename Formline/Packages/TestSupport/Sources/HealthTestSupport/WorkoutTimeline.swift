import Core
import Foundation

/// The true motion of the synthetic runner, one entry per whole second: the series every sampled metric is cut from.
struct WorkoutTimeline: Sendable, Equatable {
    /// True speed during second `i`, m/s.
    let speed: [Double]
    /// True grade during second `i` (fraction).
    let grade: [Double]
    /// `speedPrefix[i]` = metres covered before second `i` starts; one more entry than `speed`.
    private let speedPrefix: [Double]
    private let gradePrefix: [Double]

    init(speed: [Double], grade: [Double]) {
        self.speed = speed
        self.grade = grade
        speedPrefix = Self.prefixSums(speed)
        gradePrefix = Self.prefixSums(grade)
    }

    /// Whole seconds simulated.
    var duration: TimeInterval { Double(speed.count) }
    /// Metres covered by the end.
    var distance: Double { speedPrefix.last ?? 0 }

    /// Metres covered after `time` seconds (clamped to the workout).
    func distance(at time: TimeInterval) -> Double { Self.integral(speedPrefix, speed, upTo: time) }

    /// Mean true speed over `start ..< end` seconds.
    func meanSpeed(from start: TimeInterval, to end: TimeInterval) -> Double {
        Self.mean(speedPrefix, speed, from: start, to: end)
    }

    /// Mean true grade over `start ..< end` seconds.
    func meanGrade(from start: TimeInterval, to end: TimeInterval) -> Double {
        Self.mean(gradePrefix, grade, from: start, to: end)
    }

    /// Seconds from the start at which `meters` have been covered; `nil` when the workout is shorter than that.
    func time(atDistance meters: Double) -> TimeInterval? {
        guard meters >= 0, meters < distance else { return nil }
        // Binary search for the second in which the distance is reached.
        var low = 0
        var high = speed.count
        while low < high {
            let middle = (low + high) / 2
            if speedPrefix[middle + 1] <= meters { low = middle + 1 } else { high = middle }
        }
        guard low < speed.count, speed[low] > 0 else { return nil }
        return Double(low) + (meters - speedPrefix[low]) / speed[low]
    }

    private static func prefixSums(_ values: [Double]) -> [Double] {
        var sums = [Double](repeating: 0, count: values.count + 1)
        for index in values.indices { sums[index + 1] = sums[index] + values[index] }
        return sums
    }

    /// ∫₀ᵗ of the piecewise-constant series.
    private static func integral(_ prefix: [Double], _ values: [Double], upTo time: TimeInterval) -> Double {
        let clamped = min(Double(values.count), max(0, time))
        let whole = Int(clamped.rounded(.down))
        guard whole < values.count else { return prefix[values.count] }
        return prefix[whole] + (clamped - Double(whole)) * values[whole]
    }

    private static func mean(_ prefix: [Double], _ values: [Double], from start: TimeInterval, to end: TimeInterval) -> Double {
        let lower = min(Double(values.count), max(0, start))
        let upper = min(Double(values.count), max(lower, end))
        guard upper > lower else {
            let index = min(values.count - 1, max(0, Int(lower.rounded(.down))))
            return values.isEmpty ? 0 : values[index]
        }
        return (integral(prefix, values, upTo: upper) - integral(prefix, values, upTo: lower)) / (upper - lower)
    }
}

extension WorkoutTimeline {
    /// Longest workout the generator will simulate (12 h); a distance that needs longer is a configuration error.
    static let maximumSeconds = 43_200

    /// Simulates the runner second by second: the intended pace, slowed or sped up by the hill underfoot,
    /// followed with a 5 s lag, plus a slow random wander.
    static func simulate(_ config: SyntheticWorkoutConfig) throws -> WorkoutTimeline {
        var generator = SeededGenerator(seed: SyntheticWorkoutGenerator.streamSeed(config.seed, stream: 1))
        let wanderCorrelation = 0.98
        let wanderInnovation = (1 - wanderCorrelation * wanderCorrelation).squareRoot() * config.speedWander
        var wander = generator.nextGaussian() * config.speedWander

        let plannedSeconds: Double
        let targetDistance: Double?
        switch config.length {
        case .duration(let seconds):
            plannedSeconds = seconds.rounded()
            targetDistance = nil
        case .distance(let meters):
            let range = config.speedProfile.speedRange
            plannedSeconds = meters / ((range.lowerBound + range.upperBound) / 2)
            targetDistance = meters
        }

        var speeds = [Double]()
        var grades = [Double]()
        speeds.reserveCapacity(Int(plannedSeconds) + 64)
        grades.reserveCapacity(Int(plannedSeconds) + 64)
        var covered = 0.0
        var lagged = config.speedProfile.initialSpeed
        var second = 0
        while second < maximumSeconds {
            if let targetDistance {
                if covered >= targetDistance { break }
            } else if Double(second) >= plannedSeconds {
                break
            }
            let time = Double(second) + 0.5
            let hill = config.terrain.grade(atDistance: covered)
            let effort = max(0.3, 1 - config.gradeSpeedSensitivity * hill)
            let target = config.speedProfile.targetSpeed(at: time, duration: plannedSeconds) * effort
            lagged += (target - lagged) * 0.2
            wander = wanderCorrelation * wander + wanderInnovation * generator.nextGaussian()
            let speed = max(0.5, lagged + wander)
            speeds.append(speed)
            grades.append(config.terrain.grade(atDistance: covered + speed / 2))
            covered += speed
            second += 1
        }
        if let targetDistance, covered < targetDistance {
            throw SyntheticWorkoutError.invalidConfiguration("length: \(targetDistance) m takes longer than 12 hours at this pace")
        }
        return WorkoutTimeline(speed: speeds, grade: grades)
    }
}
