import Core
import Foundation

/// Contents of `preferences.json`.
public struct ExportedPreferences: Codable, Sendable, Equatable {
    public var display: DisplayPreferences
    public var onboarding: OnboardingState
    public var hasSeenFirstResult: Bool

    public init(display: DisplayPreferences, onboarding: OnboardingState, hasSeenFirstResult: Bool) {
        self.display = display
        self.onboarding = onboarding
        self.hasSeenFirstResult = hasSeenFirstResult
    }
}

/// Contents of `health-cache.json`: everything Formline derived from HealthKit and kept on this device.
public struct ExportedHealthCache: Codable, Sendable, Equatable {
    public var driftReports: [CachedDriftReport]
    public var workoutShoeTags: [WorkoutShoeTag]
    public var watchMetricSeries: [WatchMetricSeries]

    public init(driftReports: [CachedDriftReport], workoutShoeTags: [WorkoutShoeTag], watchMetricSeries: [WatchMetricSeries]) {
        self.driftReports = driftReports
        self.workoutShoeTags = workoutShoeTags
        self.watchMetricSeries = watchMetricSeries
    }
}

/// Contents of `pain-journal.json`.
public struct ExportedPainJournal: Codable, Sendable, Equatable {
    public var entries: [PainEntry]
    public var patterns: [StoredPainPattern]

    public init(entries: [PainEntry], patterns: [StoredPainPattern]) {
        self.entries = entries
        self.patterns = patterns
    }
}

/// Contents of `manifest.json`.
public struct ExportManifest: Codable, Sendable, Equatable {
    public var formatVersion: Int
    public var exportedAt: Date
    public var includesMedia: Bool
    /// Records in the export per `RecordKind.rawValue`, with an entry for every kind. `sessionVideo` and
    /// `poseTrack` are 0 when media was left out.
    public var recordCounts: [String: Int]
    /// Media files copied into the export (0 when media was left out).
    public var mediaFileCount: Int

    public init(formatVersion: Int, exportedAt: Date, includesMedia: Bool, recordCounts: [String: Int], mediaFileCount: Int) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.includesMedia = includesMedia
        self.recordCounts = recordCounts
        self.mediaFileCount = mediaFileCount
    }
}

/// What `DataExporter` puts in an export.
public struct ExportOptions: Sendable, Equatable {
    /// Copy videos, pose tracks and thumbnails into the export. Turn off for a small, numbers-only export.
    public var includeMedia: Bool

    public init(includeMedia: Bool = true) {
        self.includeMedia = includeMedia
    }
}
