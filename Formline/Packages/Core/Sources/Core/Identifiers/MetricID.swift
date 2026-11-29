import Foundation

public enum MetricUnit: String, Codable, Sendable, CaseIterable {
    case stepsPerMinute
    case percentLegLength
    case centimeters
    case degrees
    case milliseconds
    case percent
    case metersPerSecond
    case watts
    case beatsPerMinute
}

/// Where a metric's numbers come from.
public enum MetricSource: String, Codable, Sendable, CaseIterable {
    case sideCamera
    case rearCamera
    case watch
}

/// Every reported quantity in the catalog (spec §4). The raw value is the stable storage key.
/// Catalog rows that report two quantities (S7, S8, S11, S12, S13, R1, R2, W5) get one case per quantity.
public enum MetricID: String, Codable, Sendable, CaseIterable, Hashable, CodingKeyRepresentable {
    // Side view
    case cadence = "S1"
    case footLandingDistance = "S2"
    case shankAngleAtIC = "S3"
    case kneeFlexionAtIC = "S4"
    case peakStanceKneeFlexion = "S5"
    case trunkLean = "S6"
    case verticalOscillation = "S7"
    case verticalRatio = "S7.ratio"
    case groundContactTime = "S8"
    case dutyFactor = "S8.duty"
    case footStrikeAngle = "S9"
    case hipExtensionAtTO = "S10"
    case speed = "S11"
    case stepLength = "S11.step"
    case neckFlexion = "S12.neck"
    case elbowRange = "S12.elbow"
    case symmetryFootLanding = "S13.S2"
    case symmetryKneeFlexionAtIC = "S13.S4"
    case symmetryGroundContactTime = "S13.S8"
    // Rear view [v1.1]
    case pelvicDropLeft = "R1.left"
    case pelvicDropRight = "R1.right"
    case kneeFrontalAngleLeft = "R2.left"
    case kneeFrontalAngleRight = "R2.right"
    case stepWidth = "R3"
    case armCrossover = "R4"
    // Watch / HealthKit (whole run)
    case watchCadence = "W1"
    case watchGroundContactTime = "W2"
    case watchVerticalOscillation = "W3"
    case watchStrideLength = "W4"
    case watchPower = "W5"
    case watchSpeed = "W5.speed"
    case watchHeartRate = "W6"

    /// Catalog row, e.g. "S7" for both vertical oscillation and vertical ratio.
    public var catalogCode: String {
        String(rawValue.split(separator: ".", maxSplits: 1).first ?? Substring(rawValue))
    }

    public var source: MetricSource {
        switch rawValue.first {
        case "S": .sideCamera
        case "R": .rearCamera
        default: .watch
        }
    }

    /// The camera view that can see this metric; `nil` for Watch metrics.
    public var view: CameraView? {
        switch source {
        case .sideCamera: .side
        case .rearCamera: .rear
        case .watch: nil
        }
    }

    public var release: ReleaseStage {
        switch self {
        case .hipExtensionAtTO, .neckFlexion, .elbowRange,
             .symmetryFootLanding, .symmetryKneeFlexionAtIC, .symmetryGroundContactTime,
             .pelvicDropLeft, .pelvicDropRight, .kneeFrontalAngleLeft, .kneeFrontalAngleRight,
             .stepWidth, .armCrossover:
            .v1_1
        default:
            .mvp
        }
    }

    /// Flag that must be on for the metric to be computed or shown; `nil` for MVP metrics.
    public var featureFlag: FeatureFlag? {
        switch self {
        case .hipExtensionAtTO: .hipExtensionMetric
        case .neckFlexion, .elbowRange: .carriageMetrics
        case .symmetryFootLanding, .symmetryKneeFlexionAtIC, .symmetryGroundContactTime: .symmetryMetrics
        case .pelvicDropLeft, .pelvicDropRight, .kneeFrontalAngleLeft, .kneeFrontalAngleRight, .stepWidth, .armCrossover: .rearView
        default: nil
        }
    }

    /// `[F]` metrics need FootPose heel/toe keypoints for full confidence (S2, S8, S9).
    public var requiresFootModel: Bool {
        switch self {
        case .footLandingDistance, .groundContactTime, .dutyFactor, .footStrikeAngle: true
        default: false
        }
    }

    /// Observation metrics are described, never banded into a status, and (with one S12 exception) never a Focus.
    public var isObservation: Bool {
        switch self {
        case .neckFlexion, .elbowRange, .armCrossover: true
        default: false
        }
    }

    /// Canonical storage unit. Lengths are centimetres, angles are flexion degrees (0° = straight).
    public var unit: MetricUnit {
        switch self {
        case .cadence, .watchCadence: .stepsPerMinute
        case .footLandingDistance, .stepWidth: .percentLegLength
        case .shankAngleAtIC, .kneeFlexionAtIC, .peakStanceKneeFlexion, .trunkLean, .footStrikeAngle,
             .hipExtensionAtTO, .neckFlexion, .elbowRange,
             .pelvicDropLeft, .pelvicDropRight, .kneeFrontalAngleLeft, .kneeFrontalAngleRight:
            .degrees
        case .verticalOscillation, .stepLength, .watchVerticalOscillation, .watchStrideLength: .centimeters
        case .verticalRatio, .dutyFactor, .symmetryFootLanding, .symmetryKneeFlexionAtIC, .symmetryGroundContactTime, .armCrossover:
            .percent
        case .groundContactTime, .watchGroundContactTime: .milliseconds
        case .speed, .watchSpeed: .metersPerSecond
        case .watchPower: .watts
        case .watchHeartRate: .beatsPerMinute
        }
    }

    /// Metrics that can never become a Focus (§4.8): S9, S11 and observation metrics.
    /// `elbowRange` is the one observation metric that may (only when < 20°).
    public var isExcludedFromFocus: Bool {
        switch self {
        case .footStrikeAngle, .speed, .stepLength: true
        case .elbowRange: false
        default: isObservation || source == .watch
        }
    }

    public static var mvpSideMetrics: [MetricID] {
        allCases.filter { $0.source == .sideCamera && $0.release == .mvp }
    }

    public static var watchMetrics: [MetricID] {
        allCases.filter { $0.source == .watch }
    }
}
