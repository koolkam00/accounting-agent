import Core
import Foundation

/// Contents of `preferences.json`.
public struct ExportedPreferences: Codable, Sendable, Equatable {
    /// Units, angle convention and results layout.
    public var display: DisplayPreferences
    /// How far the runner got through the introduction.
    public var onboarding: OnboardingState
    /// Whether the runner has seen a first result.
    public var hasSeenFirstResult: Bool

    /// Bundles the three preference records for export.
    public init(display: DisplayPreferences, onboarding: OnboardingState, hasSeenFirstResult: Bool) {
        self.display = display
        self.onboarding = onboarding
        self.hasSeenFirstResult = hasSeenFirstResult
    }
}

/// Contents of `health-cache.json`: everything Formline derived from HealthKit and kept on this device.
public struct ExportedHealthCache: Codable, Sendable, Equatable {
    /// Cached Form Drift reports, most recent workout first.
    public var driftReports: [CachedDriftReport]
    /// The shoe tagged on each workout.
    public var workoutShoeTags: [WorkoutShoeTag]
    /// The Watch readings the reports were built from.
    public var watchMetricSeries: [WatchMetricSeries]

    /// Bundles the three kinds of HealthKit-derived record for export.
    public init(driftReports: [CachedDriftReport], workoutShoeTags: [WorkoutShoeTag], watchMetricSeries: [WatchMetricSeries]) {
        self.driftReports = driftReports
        self.workoutShoeTags = workoutShoeTags
        self.watchMetricSeries = watchMetricSeries
    }
}

/// Contents of `pain-journal.json`.
public struct ExportedPainJournal: Codable, Sendable, Equatable {
    /// Journal entries, newest first.
    public var entries: [PainEntry]
    /// Saved patterns, newest first.
    public var patterns: [StoredPainPattern]

    /// Bundles the journal for export.
    public init(entries: [PainEntry], patterns: [StoredPainPattern]) {
        self.entries = entries
        self.patterns = patterns
    }
}

/// Contents of `manifest.json`.
public struct ExportManifest: Codable, Sendable, Equatable {
    /// `ExportFile.formatVersion` at the time of the export.
    public var formatVersion: Int
    /// When the export was made, from the injected clock.
    public var exportedAt: Date
    /// False when the export was made without videos, pose tracks and thumbnails.
    public var includesMedia: Bool
    /// Records in the export per `RecordKind.rawValue`, with an entry for every kind. It counts what was
    /// written: `sessionVideo` and `poseTrack` are 0 when media was left out, and a stored record that could not
    /// be read is neither exported nor counted.
    public var recordCounts: [String: Int]
    /// Media files copied into the export (0 when media was left out).
    public var mediaFileCount: Int

    /// Creates a manifest; `DataExporter` is what normally does.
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

    /// By default an export is complete: media included.
    public init(includeMedia: Bool = true) {
        self.includeMedia = includeMedia
    }
}
