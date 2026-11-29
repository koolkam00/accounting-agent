#if os(iOS)
import Core
import CoreLocation
import Foundation
import HealthKit

/// HealthKit as a `HealthDataSource` (spec §4.5). **Read-only**: it asks for read access with an empty share
/// set and only ever runs queries. There is no write path in this type, this package or the port it implements.
///
/// The adapter is deliberately thin. It translates HealthKit objects into plain values and hands them to the
/// pure helpers that hold every decision: `WatchCadence` (step counts → cadence), `ReadingNormalizer`
/// (readings → samples), `GradeEstimator` (route → grade) and `WorkoutKindRule`.
///
/// Location: the workout route is reduced to (time, distance step, altitude) inside `gradeSamples(in:)` and
/// only a grade series is returned. Coordinates never leave this file and are never stored.
///
/// Not compiled on Linux; verified on the macOS CI runner.
public struct HealthKitDataSource: HealthDataSource {
    private let store: HKHealthStore

    /// Creates a data source. Share one `HKHealthStore` across the app when you already have one.
    public init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    /// False where HealthKit does not exist (for example some iPads).
    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// The quantity types Formline reads: the Watch metrics of spec §4.5, plus the distance type that holds a
    /// workout's total distance.
    static var quantityIdentifiers: [HKQuantityTypeIdentifier] {
        [.stepCount, .runningGroundContactTime, .runningVerticalOscillation, .runningStrideLength,
         .runningPower, .runningSpeed, .heartRate, .distanceWalkingRunning]
    }

    /// Everything Formline asks to read: running workouts, their routes, and the quantity types above.
    static var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        for identifier in quantityIdentifiers { types.insert(HKQuantityType(identifier)) }
        return types
    }

    /// Asks for read access. The share set is empty: Formline never writes to Health.
    public func requestReadAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    /// Running workouts that start in `start ..< end`, oldest first.
    public func runningWorkouts(from start: Date, to end: Date) async throws -> [WorkoutSummary] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .running),
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
        ])
        let descriptor = HKSampleQueryDescriptor(predicates: [HKSamplePredicate.workout(predicate)],
                                                 sortDescriptors: [SortDescriptor(\HKWorkout.startDate)], limit: nil)
        let workouts = try await descriptor.result(for: store)
        return workouts.map(Self.summary(of:))
    }

    /// Samples of one Watch metric across a workout, in the metric's canonical unit. Empty when the metric was
    /// not recorded (or read access was not given: HealthKit does not tell the two apart).
    public func samples(for metric: MetricID, in workout: WorkoutSummary) async throws -> [TimedSample] {
        let duration = workout.durationSeconds
        if metric == .watchCadence {
            // There is no cadence type in HealthKit: W1 comes from step counts.
            return WatchCadence().series(from: try await stepSamples(in: workout), workoutDuration: duration)
        }
        guard let quantity = Self.quantity(for: metric) else { return [] }
        let entries = try await seriesEntries(of: quantity.type, in: workout, includingSamples: false)
        let readings = entries.map { entry in
            QuantityReading(start: entry.dateInterval.start.timeIntervalSince(workout.start),
                            end: entry.dateInterval.end.timeIntervalSince(workout.start),
                            value: entry.quantity.doubleValue(for: quantity.unit))
        }
        return ReadingNormalizer.samples(from: readings, workoutDuration: duration)
    }

    /// Grade from the workout route; empty when the workout has no route (indoor runs, location off).
    public func gradeSamples(in workout: WorkoutSummary) async throws -> [TimedSample] {
        let lookup = HKSampleQueryDescriptor(predicates: [HKSamplePredicate.workout(HKQuery.predicateForObject(with: workout.id))],
                                             sortDescriptors: [SortDescriptor(\HKWorkout.startDate)], limit: 1)
        guard let stored = try await lookup.result(for: store).first else { return [] }
        let routeQuery = HKSampleQueryDescriptor(predicates: [HKSamplePredicate.workoutRoute(HKQuery.predicateForObjects(from: stored))],
                                                 sortDescriptors: [SortDescriptor(\HKWorkoutRoute.startDate)], limit: nil)
        let routes = try await routeQuery.result(for: store)
        var points: [RoutePoint] = []
        var previous: CLLocation?
        for route in routes {
            for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
                // Only time, distance from the previous point and altitude are kept. No coordinates.
                points.append(RoutePoint(t: location.timestamp.timeIntervalSince(workout.start),
                                         stepMeters: previous.map { location.distance(from: $0) } ?? 0,
                                         altitude: location.altitude, verticalAccuracy: location.verticalAccuracy))
                previous = location
            }
        }
        return GradeEstimator().gradeSamples(from: points, workoutDuration: workout.durationSeconds)
    }

    // MARK: - Reading

    /// The individual quantities of a type over the workout's time span. Older workouts are condensed into
    /// series samples by HealthKit, so the series query is what returns the original resolution.
    private func seriesEntries(of type: HKQuantityType, in workout: WorkoutSummary,
                               includingSamples: Bool) async throws -> [HKQuantitySeriesSampleQueryDescriptor.Result] {
        let window = HKQuery.predicateForSamples(withStart: workout.start, end: workout.end, options: [])
        let options: HKQuantitySeriesSampleQueryDescriptor.Options = includingSamples ? [.includeSample] : []
        let descriptor = HKQuantitySeriesSampleQueryDescriptor(predicate: HKSamplePredicate.quantitySample(type: type, predicate: window),
                                                               options: options)
        var entries: [HKQuantitySeriesSampleQueryDescriptor.Result] = []
        for try await entry in descriptor.results(for: store) {
            entries.append(entry)
        }
        return entries
    }

    /// Step-count samples with their source, so `WatchCadence` can keep the Watch's count and not add the
    /// iPhone's count of the same steps to it.
    private func stepSamples(in workout: WorkoutSummary) async throws -> [StepCountSample] {
        let entries = try await seriesEntries(of: HKQuantityType(.stepCount), in: workout, includingSamples: true)
        return entries.map { entry in
            let revision = entry.sample?.sourceRevision
            return StepCountSample(start: entry.dateInterval.start.timeIntervalSince(workout.start),
                                   end: entry.dateInterval.end.timeIntervalSince(workout.start),
                                   steps: entry.quantity.doubleValue(for: HKUnit.count()),
                                   sourceID: revision?.source.bundleIdentifier,
                                   isFromWatch: revision?.productType?.lowercased().hasPrefix("watch") ?? false)
        }
    }

    // MARK: - Translation

    /// The HealthKit type and the unit that yields the metric's canonical unit (ms, cm, W, m/s, bpm).
    private static func quantity(for metric: MetricID) -> (type: HKQuantityType, unit: HKUnit)? {
        switch metric {
        case .watchGroundContactTime:
            return (HKQuantityType(.runningGroundContactTime), HKUnit.secondUnit(with: .milli))
        case .watchVerticalOscillation:
            return (HKQuantityType(.runningVerticalOscillation), HKUnit.meterUnit(with: .centi))
        case .watchStrideLength:
            return (HKQuantityType(.runningStrideLength), HKUnit.meterUnit(with: .centi))
        case .watchPower:
            return (HKQuantityType(.runningPower), HKUnit.watt())
        case .watchSpeed:
            return (HKQuantityType(.runningSpeed), HKUnit.meter().unitDivided(by: HKUnit.second()))
        case .watchHeartRate:
            return (HKQuantityType(.heartRate), HKUnit.count().unitDivided(by: HKUnit.minute()))
        default:
            return nil
        }
    }

    private static func summary(of workout: HKWorkout) -> WorkoutSummary {
        let distance = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: HKUnit.meter())
        let isIndoor = workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool
        return WorkoutSummary(id: workout.uuid, start: workout.startDate, end: workout.endDate, distanceMeters: distance,
                              kind: WorkoutKindRule.kind(isIndoor: isIndoor))
    }
}
#endif
