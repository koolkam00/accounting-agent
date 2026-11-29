import Core
import Foundation

/// Whether a tracked person's legs are moving.
enum Movement: Sendable, Equatable {
    case moving
    case still
    /// Not watched long enough, or the legs were never seen.
    case undetermined
}

/// How much a person's ankles move relative to their hips, as a spread (standard deviation over both image axes)
/// in body heights. Two estimates are kept per body side: one over the person's whole time in view (whole-clip
/// decisions) and one that forgets (live decisions). The larger side is reported, so one hidden leg does not matter.
struct LimbActivity: Sendable {
    private var lifetime = [SpreadAccumulator](repeating: SpreadAccumulator(), count: BodySide.allCases.count)
    private var recent = [RecentSpread](repeating: RecentSpread(), count: BodySide.allCases.count)

    mutating func add(_ offset: Vector2, side: BodySide, timestamp: TimeInterval, memorySeconds: TimeInterval) {
        guard offset.x.isFinite, offset.y.isFinite else { return }
        let index = side == .left ? 0 : 1
        lifetime[index].add(offset)
        recent[index].add(offset, timestamp: timestamp, memorySeconds: memorySeconds)
    }

    /// Spread over everything seen so far; `nil` until one side has enough samples.
    var lifetimeSpread: Double? { lifetime.compactMap(\.spread).max() }
    /// Spread over roughly the last `memorySeconds`; `nil` until one side has enough samples.
    var recentSpread: Double? { recent.compactMap(\.spread).max() }

    static func movement(spread: Double?, watchedSeconds: TimeInterval, configuration: RunnerTracker.Configuration) -> Movement {
        guard let spread else { return .undetermined }
        if spread >= configuration.minimumLimbSpread { return .moving }
        return watchedSeconds >= configuration.stillnessEvidenceSeconds ? .still : .undetermined
    }
}

/// Running mean and total squared deviation of 2D points (Welford's update), with equal weight for every sample.
private struct SpreadAccumulator: Sendable {
    private var count = 0
    private var mean = Vector2.zero
    private var squaredDeviations = 0.0

    mutating func add(_ point: Vector2) {
        count += 1
        let before = point - mean
        mean = mean + before / Double(count)
        squaredDeviations += before.dot(point - mean)
    }

    var spread: Double? {
        guard count >= RunnerTracker.Configuration.minimumSpreadSamples else { return nil }
        return (squaredDeviations / Double(count)).squareRoot()
    }
}

/// The same spread with exponential forgetting (time constant `memorySeconds`), corrected for its start-up bias so
/// the first second is not under-read.
private struct RecentSpread: Sendable {
    private var count = 0
    private var lastTimestamp: TimeInterval?
    private var mean = Vector2.zero
    private var variance = 0.0
    private var weight = 0.0

    mutating func add(_ point: Vector2, timestamp: TimeInterval, memorySeconds: TimeInterval) {
        count += 1
        guard let last = lastTimestamp else {
            lastTimestamp = timestamp
            mean = point
            return
        }
        let elapsed = max(0, timestamp - last)
        lastTimestamp = timestamp
        let alpha = memorySeconds > 0 ? 1 - exp(-elapsed / memorySeconds) : 1
        let deviation = point - mean
        mean = mean + deviation * alpha
        variance = (1 - alpha) * (variance + alpha * deviation.dot(deviation))
        weight += alpha * (1 - weight)
    }

    var spread: Double? {
        guard count >= RunnerTracker.Configuration.minimumSpreadSamples, weight > 0 else { return nil }
        return (variance / weight).squareRoot()
    }
}
