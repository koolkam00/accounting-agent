import Foundation

/// One HealthKit step-count sample over a workout: a number of steps in a time interval.
/// HealthKit has no cadence type (spec §4.5, W1), so cadence is worked out from these by `WatchCadence`.
public struct StepCountSample: Sendable, Equatable, Hashable {
    /// Seconds from workout start.
    public var start: TimeInterval
    /// Seconds from workout start.
    public var end: TimeInterval
    /// Steps counted in the interval (both feet).
    public var steps: Double
    /// Identifies the device or app that wrote the sample, when known. Two sources that both counted the same
    /// steps (Watch and iPhone) must not be added together.
    public var sourceID: String?
    /// True when the sample was written by an Apple Watch.
    public var isFromWatch: Bool

    /// Creates a step-count sample.
    public init(start: TimeInterval, end: TimeInterval, steps: Double, sourceID: String? = nil, isFromWatch: Bool = true) {
        self.start = start
        self.end = end
        self.steps = steps
        self.sourceID = sourceID
        self.isFromWatch = isFromWatch
    }

    /// Length of the interval in seconds.
    public var duration: TimeInterval { end - start }
}
