import Foundation

/// Versions of everything that can change a number. Sessions analysed with different versions are flagged when compared.
public struct AnalysisVersion: Codable, Sendable, Equatable, Hashable {
    public var pipeline: Int
    public var gait: Int
    public var metrics: Int
    /// `version` field of bands.json.
    public var bands: Int
    /// e.g. "vision-body-2d" or "vision-body-2d+footpose-1".
    public var poseModel: String

    public init(pipeline: Int, gait: Int, metrics: Int, bands: Int, poseModel: String) {
        self.pipeline = pipeline
        self.gait = gait
        self.metrics = metrics
        self.bands = bands
        self.poseModel = poseModel
    }
}

/// Stages reported to the progress UI, in order.
public enum AnalysisStage: String, Codable, Sendable, CaseIterable {
    case readingFrames
    case findingRunner
    case smoothing
    case detectingSteps
    case measuring
    case choosingFocus
    case saving
}

public struct AnalysisProgress: Sendable, Equatable {
    public var stage: AnalysisStage
    /// 0…1 across the whole run.
    public var fraction: Double

    public init(stage: AnalysisStage, fraction: Double) {
        self.stage = stage
        self.fraction = min(1, max(0, fraction))
    }
}

/// Why the app declined to report anything for a clip. The app refuses rather than guesses.
public enum RefusalReason: String, Codable, Sendable, CaseIterable, Hashable {
    case noRunnerDetected
    case tooFewSteps
    case clipTooShort
    case runnerTooSmall
    case poorKeypointConfidence
    case viewDoesNotMatch
    case frameRateTooLow
    case heightMissing
}

public struct AnalysisRefusal: Codable, Sendable, Equatable, Error {
    public var reasons: [RefusalReason]

    public init(reasons: [RefusalReason]) {
        self.reasons = reasons
    }
}

/// Non-fatal notes shown with a result.
public enum AnalysisWarning: String, Codable, Sendable, CaseIterable, Hashable {
    case footModelUnavailable
    case importedClip
    case speedUnknown
    case fewValidSteps
    case gravityUnknown
    case noStandingCalibration
    case singlePass
}

/// A finished analysis of one clip.
public struct SessionAnalysis: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var createdAt: Date
    public var capture: CaptureMetadata
    public var version: AnalysisVersion
    public var gait: GaitAnalysis
    public var metrics: [MetricValue]
    public var focus: FocusSelection
    public var warnings: [AnalysisWarning]

    public init(id: UUID = UUID(), createdAt: Date, capture: CaptureMetadata, version: AnalysisVersion, gait: GaitAnalysis,
                metrics: [MetricValue], focus: FocusSelection, warnings: [AnalysisWarning] = []) {
        self.id = id
        self.createdAt = createdAt
        self.capture = capture
        self.version = version
        self.gait = gait
        self.metrics = metrics
        self.focus = focus
        self.warnings = warnings
    }

    public func value(for metric: MetricID) -> MetricValue? {
        metrics.first { $0.metric == metric }
    }

    public var speedMetersPerSecond: Double? { gait.speedMetersPerSecond }
}

public enum AnalysisOutcome: Sendable, Equatable {
    case completed(SessionAnalysis)
    case refused(AnalysisRefusal)
}
