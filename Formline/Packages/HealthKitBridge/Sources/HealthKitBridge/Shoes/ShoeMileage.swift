import Core
import Foundation

/// Distance on one shoe.
public struct ShoeMileageTotal: Sendable, Equatable, Identifiable {
    /// The shoe.
    public var shoeID: UUID
    /// Starting distance plus every tagged workout, km.
    public var kilometers: Double
    /// The part that comes from tagged workouts, km.
    public var workoutKilometers: Double
    /// Tagged workouts counted (each workout once).
    public var workoutCount: Int
    /// Tagged workouts that have no distance and so add nothing; shown so the total is not taken as complete.
    public var workoutsWithoutDistance: Int

    /// Creates a total.
    public init(shoeID: UUID, kilometers: Double, workoutKilometers: Double, workoutCount: Int, workoutsWithoutDistance: Int) {
        self.shoeID = shoeID
        self.kilometers = kilometers
        self.workoutKilometers = workoutKilometers
        self.workoutCount = workoutCount
        self.workoutsWithoutDistance = workoutsWithoutDistance
    }

    /// The shoe's id.
    public var id: UUID { shoeID }
}

/// Kilometres per shoe: the distance already on the shoe when it was added plus the workouts tagged with it.
public enum ShoeMileage {
    /// Total for one shoe. A workout counts when its `shoeID` is the shoe's id; a workout listed twice counts
    /// once; a missing, negative or non-finite distance adds nothing.
    public static func total(for shoe: Shoe, workouts: [WorkoutSummary]) -> ShoeMileageTotal {
        var seen = Set<UUID>()
        var workoutKilometers = 0.0
        var count = 0
        var withoutDistance = 0
        for workout in workouts where workout.shoeID == shoe.id && seen.insert(workout.id).inserted {
            count += 1
            if let kilometers = workout.distanceKilometers, kilometers.isFinite, kilometers >= 0 {
                workoutKilometers += kilometers
            } else {
                withoutDistance += 1
            }
        }
        let starting = shoe.startingKilometers.isFinite ? max(0, shoe.startingKilometers) : 0
        return ShoeMileageTotal(shoeID: shoe.id, kilometers: starting + workoutKilometers, workoutKilometers: workoutKilometers,
                                workoutCount: count, workoutsWithoutDistance: withoutDistance)
    }

    /// Totals for several shoes, in the order given.
    public static func totals(for shoes: [Shoe], workouts: [WorkoutSummary]) -> [ShoeMileageTotal] {
        shoes.map { total(for: $0, workouts: workouts) }
    }

    /// Kilometres on one shoe.
    public static func kilometers(for shoe: Shoe, workouts: [WorkoutSummary]) -> Double {
        total(for: shoe, workouts: workouts).kilometers
    }
}
