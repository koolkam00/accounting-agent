import Core
import Foundation
import FormlineResources

/// The month of runs committed as `Resources/Fixtures/demo-workouts.json`: what simulator mode shows where a
/// device would read HealthKit. Defined by configurations, so the file can always be regenerated and a test can
/// prove the committed copy still matches.
///
/// Regenerate after an intended change:
/// `FORMLINE_WRITE_FIXTURES=1 swift test --filter DemoWorkoutsTests/testWriteDemoWorkouts` in `Packages/TestSupport`.
public enum DemoWorkouts {
    /// Base name of the fixture: `Resources/Fixtures/demo-workouts.json`.
    public static let fixtureName = "demo-workouts"
    /// File name inside `Resources/Fixtures`.
    public static let fileName = "demo-workouts.json"
    /// One-line description, repeated in `manifest.json`.
    public static let summary = "A month of synthetic running workouts for simulator mode: 16 runs sampled every 10 s (easy, interval, "
        + "progression, treadmill and long runs, plus a half marathon whose drift begins at km 15), each with its planted drift."
    /// Seconds between samples of every series in the fixture; chosen to keep the file small.
    public static let sampleInterval: TimeInterval = 10
    /// The moment the stored start offsets are relative to while generating. Any date gives the same file.
    public static let nominalAnchor = Date(timeIntervalSince1970: 1_767_225_600)

    /// One planned run: when it happens and how it is generated.
    struct Plan {
        var daysAgo: Int
        var startHour: Double
        var config: SyntheticWorkoutConfig
    }

    /// The configurations, oldest first, with start times relative to `anchor` (the start of "today").
    public static func configs(anchor: Date = nominalAnchor) -> [SyntheticWorkoutConfig] {
        plans().enumerated().map { index, plan in
            var config = plan.config
            config.seed = 2026_1100 + UInt64(index)
            config.start = anchor.addingTimeInterval(-Double(plan.daysAgo) * 86_400 + plan.startHour * 3600)
            config.sampleInterval = sampleInterval
            config.gradeSampleInterval = sampleInterval
            config.stepSampleSeconds = Int(sampleInterval)...Int(sampleInterval)
            config.updateEveryMetric { _, model in model.noiseCorrelation = 0.3 }
            return config
        }
    }

    /// Generates every workout and packs them as the fixture file.
    public static func generate() throws -> WorkoutFixtureFile {
        let workouts = try configs().map { try SyntheticWorkoutGenerator(config: $0).generate() }
        return WorkoutFixtureFile(workouts: workouts, anchor: nominalAnchor)
    }

    /// Reads the committed fixture from the FormlineResources bundle.
    public static func load() throws -> WorkoutFixtureFile {
        try WorkoutFixtureFile.decode(FormlineResources.fixtureData(named: fixtureName))
    }

    // MARK: - The month

    private static func drifts(contact: Double, cadence: Double, bounce: Double, stride: Double, heartRate: Double,
                               power: Double = 0) -> [MetricID: Double] {
        [.watchGroundContactTime: contact, .watchCadence: cadence, .watchVerticalOscillation: bounce,
         .watchStrideLength: stride, .watchHeartRate: heartRate, .watchPower: power]
    }

    private static func plans() -> [Plan] {
        let rolling = Terrain.rolling(amplitude: 0.03, wavelengthMeters: 1100)
        let gentle = Terrain.rolling(amplitude: 0.015, wavelengthMeters: 800)
        var easyWithGap = SyntheticWorkoutConfig.steady(minutes: 40, speed: 3.3)
            .withDrift(drifts(contact: 6, cadence: -1, bounce: 0.2, stride: -1, heartRate: 5))
        for metric in [MetricID.watchGroundContactTime, .watchVerticalOscillation, .watchStrideLength] {
            easyWithGap.metrics[metric]?.missing = MissingModel(stretchCount: 1, stretchSeconds: 240)
        }
        var longWithSpikes = SyntheticWorkoutConfig.hilly(minutes: 125, speed: 3.3, amplitude: 0.03, wavelengthMeters: 1200)
            .withDrift(drifts(contact: 16, cadence: -3, bounce: 0.5, stride: -3, heartRate: 12))
        longWithSpikes.metrics[.watchGroundContactTime]?.outliers = OutlierModel(rate: 0.02, magnitude: 60, randomSign: true)
        var halfMarathon = SyntheticWorkoutConfig.halfMarathon(speed: 4.05, driftOnsetKilometer: 15)
            .withDrift(drifts(contact: 14, cadence: -3, bounce: 0.5, stride: -4, heartRate: 8, power: -6))
        halfMarathon.terrain = .rolling(amplitude: 0.012, wavelengthMeters: 2500)
        let session = IntervalSession(warmupSeconds: 600, easySpeed: 3.0, fastSpeed: 4.5, fastSeconds: 180, recoverySeconds: 120, repeats: 6)

        var long1 = SyntheticWorkoutConfig.hilly(minutes: 100, speed: 3.35, amplitude: 0.03, wavelengthMeters: 1100)
        long1 = long1.withDrift(drifts(contact: 11, cadence: -2, bounce: 0.3, stride: -2, heartRate: 9))
        var long2 = SyntheticWorkoutConfig.hilly(minutes: 110, speed: 3.35, amplitude: 0.025, wavelengthMeters: 1400)
        long2 = long2.withDrift(drifts(contact: 13, cadence: -2.5, bounce: 0.4, stride: -2.5, heartRate: 10))
        var progression = SyntheticWorkoutConfig.progressive(minutes: 45, from: 3.1, to: 3.9)
        progression.terrain = gentle
        progression = progression.withDrift(drifts(contact: 6, cadence: -1, bounce: 0.1, stride: -1, heartRate: 6))
        var shortHilly = SyntheticWorkoutConfig.steady(minutes: 35, speed: 3.3)
        shortHilly.terrain = .rolling(amplitude: 0.02, wavelengthMeters: 700)
        shortHilly = shortHilly.withDrift(drifts(contact: 5, cadence: -1, bounce: 0.2, stride: -1, heartRate: 4))
        var mediumLong = SyntheticWorkoutConfig.steady(minutes: 80, speed: 3.4)
        mediumLong.terrain = rolling
        mediumLong = mediumLong.withDrift(drifts(contact: 9, cadence: -2, bounce: 0.3, stride: -2, heartRate: 8))

        func easy(_ minutes: Double, _ speed: Double, contact: Double, heartRate: Double) -> SyntheticWorkoutConfig {
            SyntheticWorkoutConfig.steady(minutes: minutes, speed: speed)
                .withDrift(drifts(contact: contact, cadence: -1, bounce: 0.2, stride: -1, heartRate: heartRate))
        }
        return [
            Plan(daysAgo: 29, startHour: 7.5, config: long1),
            Plan(daysAgo: 27, startHour: 18, config: easy(40, 3.3, contact: 5, heartRate: 5)),
            Plan(daysAgo: 25, startHour: 18.25, config: SyntheticWorkoutConfig.intervals(minutes: 50, session: session)
                .withDrift(drifts(contact: 7, cadence: -1.5, bounce: 0.2, stride: -1.5, heartRate: 7))),
            Plan(daysAgo: 23, startHour: 7, config: SyntheticWorkoutConfig.treadmill(minutes: 35, speed: 3.2)
                .withDrift(drifts(contact: 0, cadence: -1, bounce: 0, stride: 0, heartRate: 4))),
            Plan(daysAgo: 22, startHour: 8, config: long2),
            Plan(daysAgo: 20, startHour: 18, config: easyWithGap),
            Plan(daysAgo: 18, startHour: 18.25, config: progression),
            Plan(daysAgo: 16, startHour: 9, config: easy(38, 3.25, contact: 4, heartRate: 4)),
            Plan(daysAgo: 15, startHour: 7.5, config: longWithSpikes),
            Plan(daysAgo: 13, startHour: 18, config: easy(40, 3.3, contact: 6, heartRate: 5)),
            Plan(daysAgo: 11, startHour: 18.25, config: SyntheticWorkoutConfig.intervals(minutes: 52, session: session)
                .withDrift(drifts(contact: 8, cadence: -1.5, bounce: 0.3, stride: -2, heartRate: 7))),
            Plan(daysAgo: 9, startHour: 9, config: shortHilly),
            Plan(daysAgo: 8, startHour: 8, config: mediumLong),
            Plan(daysAgo: 6, startHour: 18, config: easy(40, 3.3, contact: 5, heartRate: 5)),
            Plan(daysAgo: 4, startHour: 18, config: easy(31, 3.3, contact: 3, heartRate: 3)),
            Plan(daysAgo: 1, startHour: 9, config: halfMarathon),
        ]
    }
}
