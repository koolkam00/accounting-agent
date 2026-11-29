import Core
import Foundation

/// One person followed from frame to frame: where they were last seen, how fast they were going, how tall they are
/// and whether their legs move. It holds running statistics only, never the frames themselves.
struct Tracklet: Sendable {
    let id: Int
    let firstTimestamp: TimeInterval
    private(set) var lastTimestamp: TimeInterval
    private(set) var lastCenter: Vector2
    /// Smoothed speed of the box centre, pixels per second.
    private(set) var velocity = Vector2.zero
    /// Smoothed body height, pixels (used for matching).
    private(set) var height: Double
    private(set) var frameCount = 1
    private var heightTotal: Double
    /// How much the legs have moved (see `LimbActivity`).
    private(set) var activity = LimbActivity()

    /// Time constant of the velocity estimate. The box centre wobbles with every arm and leg swing, so the speed
    /// used for prediction is averaged over about a step.
    private static let velocityMemorySeconds = 0.25
    /// Share of each new height measurement blended into the matching height.
    private static let heightBlend = 0.2

    init(id: Int, measurement: PersonMeasurement, timestamp: TimeInterval, configuration: RunnerTracker.Configuration) {
        self.id = id
        firstTimestamp = timestamp
        lastTimestamp = timestamp
        lastCenter = measurement.center
        height = measurement.height
        heightTotal = measurement.height
        record(measurement.limbOffsets, timestamp: timestamp, configuration: configuration)
    }

    mutating func append(_ measurement: PersonMeasurement, timestamp: TimeInterval, configuration: RunnerTracker.Configuration) {
        let elapsed = timestamp - lastTimestamp
        if elapsed > 0 {
            let observed = (measurement.center - lastCenter) / elapsed
            let alpha = 1 - exp(-elapsed / Self.velocityMemorySeconds)
            velocity = velocity + (observed - velocity) * alpha
        }
        lastTimestamp = timestamp
        lastCenter = measurement.center
        height += (measurement.height - height) * Self.heightBlend
        heightTotal += measurement.height
        frameCount += 1
        record(measurement.limbOffsets, timestamp: timestamp, configuration: configuration)
    }

    private mutating func record(_ offsets: [(side: BodySide, offset: Vector2)], timestamp: TimeInterval,
                                 configuration: RunnerTracker.Configuration) {
        for entry in offsets {
            activity.add(entry.offset, side: entry.side, timestamp: timestamp, memorySeconds: configuration.recentMovementSeconds)
        }
    }

    /// Where the person should be at `timestamp` if they kept their speed. The look-ahead is capped at
    /// `maximumGapSeconds`, after which the person counts as gone anyway.
    func predictedCenter(at timestamp: TimeInterval, configuration: RunnerTracker.Configuration) -> Vector2 {
        let elapsed = min(max(0, timestamp - lastTimestamp), max(0, configuration.maximumGapSeconds))
        return lastCenter + velocity * elapsed
    }

    var duration: TimeInterval { lastTimestamp - firstTimestamp }
    var meanHeight: Double { heightTotal / Double(frameCount) }

    /// Movement judged over the person's whole time in view (whole-clip decisions).
    func lifetimeMovement(_ configuration: RunnerTracker.Configuration) -> Movement {
        LimbActivity.movement(spread: activity.lifetimeSpread, watchedSeconds: duration, configuration: configuration)
    }

    /// Movement judged over about the last second (live decisions).
    func recentMovement(_ configuration: RunnerTracker.Configuration) -> Movement {
        LimbActivity.movement(spread: activity.recentSpread, watchedSeconds: duration, configuration: configuration)
    }

    func overlaps(_ other: Tracklet) -> Bool {
        firstTimestamp <= other.lastTimestamp && other.firstTimestamp <= lastTimestamp
    }
}
