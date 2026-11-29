import Core
import Foundation

/// Why `bands.json` was rejected. The catalog is refused as a whole: a half-valid catalog would silently judge
/// some metrics against wrong or missing bands.
public enum BandsCatalogError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The file is not JSON of the expected shape (missing field, wrong type, …).
    case malformed(String)
    /// `version` must be 1 or greater (the scaffold placeholder is version 0).
    case invalidVersion(Int)
    /// A key under `metrics` is not a `MetricID` raw value.
    case unknownMetricKey(String)
    /// A camera metric (side or rear view) has no row.
    case missingMetric(MetricID)
    /// The speed table has no rows.
    case emptySpeedTable
    /// Speeds in the speed table are not strictly ascending.
    case unsortedSpeedTable
    /// The row used when speed is unknown (`defaultSpeedMetersPerSecond`) is not in the speed table.
    case missingSpeedRow(Double)
    /// A band whose lower edge is not below its upper edge. The text says where ("S2", "speed 3.3 cadence").
    case invertedBand(String)
    /// A number that must be finite is NaN or infinite. The text says where.
    case nonFiniteNumber(String)
    /// The status policy needs a band and the row has none.
    case missingBand(MetricID)
    /// Evidence grades: one or two for a banded metric, at most two otherwise, no repeats.
    case invalidGrades(MetricID)
    /// `requiredSteps` must be at least 1.
    case invalidRequiredSteps(MetricID)
    /// An MDC prior must be a positive finite number.
    case invalidMinimumDetectableChange(MetricID)
    /// A frame-rate key is not an `FPSTier` raw value.
    case unknownFrameRateTier(MetricID, String)
    /// An environment key is not a `CaptureEnvironment` raw value.
    case unknownEnvironment(MetricID, String)
    /// A confidence threshold outside 0…1, or foot-strike thresholds in the wrong order.
    case invalidThreshold(MetricID)

    public var description: String {
        switch self {
        case .malformed(let detail): "bands.json is malformed: \(detail)"
        case .invalidVersion(let version): "bands.json version \(version) is not usable (must be 1 or greater)"
        case .unknownMetricKey(let key): "bands.json has a row for an unknown metric key \"\(key)\""
        case .missingMetric(let metric): "bands.json has no row for \(metric.rawValue)"
        case .emptySpeedTable: "bands.json has an empty speed table"
        case .unsortedSpeedTable: "bands.json speed table is not in strictly ascending speed order"
        case .missingSpeedRow(let speed): "bands.json speed table has no row for the default speed \(speed) m/s"
        case .invertedBand(let place): "bands.json has an inverted band at \(place)"
        case .nonFiniteNumber(let place): "bands.json has a non-finite number at \(place)"
        case .missingBand(let metric): "bands.json row \(metric.rawValue) needs a band for its status policy"
        case .invalidGrades(let metric): "bands.json row \(metric.rawValue) has invalid evidence grades"
        case .invalidRequiredSteps(let metric): "bands.json row \(metric.rawValue) needs requiredSteps of at least 1"
        case .invalidMinimumDetectableChange(let metric): "bands.json row \(metric.rawValue) has an MDC that is not a positive number"
        case .unknownFrameRateTier(let metric, let key): "bands.json row \(metric.rawValue) names an unknown frame-rate tier \"\(key)\""
        case .unknownEnvironment(let metric, let key): "bands.json row \(metric.rawValue) names an unknown environment \"\(key)\""
        case .invalidThreshold(let metric): "bands.json row \(metric.rawValue) has an invalid threshold"
        }
    }
}
