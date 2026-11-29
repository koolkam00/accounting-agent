import Core
import HealthTestSupport
import XCTest
@testable import HealthKitBridge

extension SyntheticWorkout {
    var series: WorkoutSeries {
        var samples = self.samples
        samples[.watchCadence] = cadenceSamples
        return WorkoutSeries(samples: samples, grade: grade)
    }
}

final class ExperimentTests: XCTestCase {
    func testTimingAndRecovery() throws {
        var config = SyntheticWorkoutConfig.steady(minutes: 40, speed: 3.3, seed: 7)
        config = config.withDrift([.watchGroundContactTime: 12, .watchHeartRate: 8, .watchCadence: -3])
        let workout = try SyntheticWorkoutGenerator(config: config).generate()
        let analyzer = DriftAnalyzer()
        let start = Date()
        let estimates = analyzer.estimates(workout: workout.summary, series: workout.series)
        print("elapsed", Date().timeIntervalSince(start))
        for e in estimates { print(e.metric.rawValue, e.drift as Any, e.interval95 as Any, e.sampleCount, e.unavailableReason as Any, e.gradeAdjusted) }
    }

    func testCoverage() throws {
        var covered = 0, total = 0
        var widths: [Double] = []
        let start = Date()
        for seed in 0..<60 {
            var config = SyntheticWorkoutConfig.steady(minutes: 35, speed: 3.3, seed: UInt64(1000 + seed))
            config = config.withDrift([.watchGroundContactTime: 10])
            let workout = try SyntheticWorkoutGenerator(config: config).generate()
            let e = DriftAnalyzer().estimate(for: .watchGroundContactTime, workout: workout.summary, series: workout.series)
            if let i = e.interval95 { total += 1; if i.contains(10) { covered += 1 }; widths.append(i.width) }
        }
        print("coverage", covered, total, "meanwidth", widths.reduce(0,+)/Double(widths.count), "elapsed", Date().timeIntervalSince(start))
    }
}
