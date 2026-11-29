import Foundation

/// Every open question and every post-MVP capability sits behind one of these, with a safe default.
public enum FeatureFlag: String, Codable, Sendable, CaseIterable, Hashable {
    // MVP-era switches
    /// Use FootPose heel/toe keypoints when a model file is present. With no model the [F] metrics fall back regardless.
    case footPose
    /// LiDAR depth at the runner plane for scale.
    case lidarScale
    /// `BGContinuedProcessingTask` for analysis on iOS 26+.
    case continuedBackgroundProcessing
    /// On-device Foundation Models summaries (iOS 26+). Off: summaries are templated.
    case foundationModelsSummaries
    /// Form Drift for indoor/treadmill workouts (open question: W2–W4 availability on treadmills).
    case treadmillDriftAnalysis
    // v1.1
    case rearView
    case hipExtensionMetric
    case carriageMetrics
    case symmetryMetrics
    case watchCompanion
    case voiceCommands
    case shoeTest
    case painJournal
    case painPatterns
    case pdfReport
    case coachMode
    case pencilAnnotation
    /// Camera-derived sessions and videos sync to the user's private iCloud database. Pending a legal check.
    case iCloudSessionSync
    case appClip
    case extendedDrillLibrary
    // v2 (protocols + flags only)
    case webCapture
    case ftmsTreadmillSpeed
    case multiCamera
    case pose3D
    case rearfootResearch
    case localization
    case referenceObjectScale

    public var release: ReleaseStage {
        switch self {
        case .footPose, .lidarScale, .continuedBackgroundProcessing, .foundationModelsSummaries, .treadmillDriftAnalysis:
            .mvp
        case .rearView, .hipExtensionMetric, .carriageMetrics, .symmetryMetrics, .watchCompanion, .voiceCommands,
             .shoeTest, .painJournal, .painPatterns, .pdfReport, .coachMode, .pencilAnnotation,
             .iCloudSessionSync, .appClip, .extendedDrillLibrary:
            .v1_1
        case .webCapture, .ftmsTreadmillSpeed, .multiCamera, .pose3D, .rearfootResearch, .localization, .referenceObjectScale:
            .v2
        }
    }

    /// Safe defaults: everything post-MVP is off; nothing that touches iCloud or guesses is on.
    public var defaultValue: Bool {
        switch self {
        case .footPose, .continuedBackgroundProcessing: true
        default: false
        }
    }

    public var summary: String {
        switch self {
        case .footPose: "Use the FootPose heel/toe model when its file is bundled"
        case .lidarScale: "Estimate scale from LiDAR depth at the runner plane"
        case .continuedBackgroundProcessing: "Keep analysing in the background on iOS 26+"
        case .foundationModelsSummaries: "Write summaries with the on-device language model"
        case .treadmillDriftAnalysis: "Form Drift for treadmill workouts"
        case .rearView: "Rear-view capture and metrics R1–R4"
        case .hipExtensionMetric: "S10 hip extension at toe-off"
        case .carriageMetrics: "S12 head and arm carriage"
        case .symmetryMetrics: "S13 left/right symmetry"
        case .watchCompanion: "Apple Watch remote, live form page and checkpoint haptics"
        case .voiceCommands: "Opt-in on-device voice commands while armed"
        case .shoeTest: "Shoe Test protocol"
        case .painJournal: "Device-only pain journal"
        case .painPatterns: "Patterns between pain entries and form"
        case .pdfReport: "PDF report"
        case .coachMode: "Coach mode beta"
        case .pencilAnnotation: "Pencil annotation on iPad"
        case .iCloudSessionSync: "Sync camera sessions and videos through the user's private iCloud"
        case .appClip: "App Clip demo"
        case .extendedDrillLibrary: "60-drill library"
        case .webCapture: "Web capture for athletes without an iPhone"
        case .ftmsTreadmillSpeed: "Read belt speed from FTMS treadmills"
        case .multiCamera: "Multi-camera capture"
        case .pose3D: "3D pose features"
        case .rearfootResearch: "Rearfoot research beta"
        case .localization: "Localized copy"
        case .referenceObjectScale: "Scale from treadmill belt calibration or a known object"
        }
    }
}

public protocol FeatureFlagProviding: Sendable {
    func isEnabled(_ flag: FeatureFlag) -> Bool
}

/// Immutable snapshot of flag values. Pipelines take a snapshot so a run is internally consistent.
public struct FeatureFlags: FeatureFlagProviding, Codable, Sendable, Equatable {
    public private(set) var overrides: [String: Bool]

    public init(overrides: [FeatureFlag: Bool] = [:]) {
        self.overrides = Dictionary(uniqueKeysWithValues: overrides.map { ($0.key.rawValue, $0.value) })
    }

    /// Defaults only: the shipping MVP configuration.
    public static let defaults = FeatureFlags()

    public func isEnabled(_ flag: FeatureFlag) -> Bool {
        overrides[flag.rawValue] ?? flag.defaultValue
    }

    public func setting(_ flag: FeatureFlag, to value: Bool) -> FeatureFlags {
        var copy = self
        copy.overrides[flag.rawValue] = value
        return copy
    }

    /// True when the metric's flag (if any) is on.
    public func allows(_ metric: MetricID) -> Bool {
        guard let flag = metric.featureFlag else { return true }
        return isEnabled(flag)
    }
}
