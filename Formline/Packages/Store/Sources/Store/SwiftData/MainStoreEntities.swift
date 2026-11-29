#if canImport(SwiftData)
import Foundation
import SwiftData

// Entities of the MAIN store: camera-derived results and things the runner typed in.
// No HealthKit-derived and no pain data may ever be added to this file's schema (see `StoreSchema`).

/// One analysed session. `analysisPayload` is the JSON-encoded `SessionAnalysis`; the other columns are copied
/// out of it (or sit next to it) so the store can sort and filter without decoding.
@Model
final class SessionEntity {
    @Attribute(.unique) var sessionID: UUID
    var capturedAt: Date
    var viewRaw: String
    var environmentRaw: String
    var isArchived: Bool
    var videoFileName: String?
    var poseTrackFileName: String?
    var thumbnailFileName: String?
    var note: String?
    var analysisPayload: Data

    init(_ row: SessionRow) {
        sessionID = row.sessionID
        capturedAt = row.capturedAt
        viewRaw = row.viewRaw
        environmentRaw = row.environmentRaw
        isArchived = row.isArchived
        videoFileName = row.videoFileName
        poseTrackFileName = row.poseTrackFileName
        thumbnailFileName = row.thumbnailFileName
        note = row.note
        analysisPayload = row.analysisPayload
    }

    /// Overwrites everything except the id.
    func apply(_ row: SessionRow) {
        capturedAt = row.capturedAt
        viewRaw = row.viewRaw
        environmentRaw = row.environmentRaw
        isArchived = row.isArchived
        videoFileName = row.videoFileName
        poseTrackFileName = row.poseTrackFileName
        thumbnailFileName = row.thumbnailFileName
        note = row.note
        analysisPayload = row.analysisPayload
    }

    /// The media files the session refers to, from the three name columns only (the payload is not decoded).
    var mediaFiles: [MediaFile] {
        MediaFile.files(videoFileName: videoFileName, poseTrackFileName: poseTrackFileName, thumbnailFileName: thumbnailFileName)
    }

    var row: SessionRow {
        SessionRow(sessionID: sessionID, capturedAt: capturedAt, viewRaw: viewRaw, environmentRaw: environmentRaw,
                   isArchived: isArchived, videoFileName: videoFileName, poseTrackFileName: poseTrackFileName,
                   thumbnailFileName: thumbnailFileName, note: note, analysisPayload: analysisPayload)
    }
}

/// One shoe. `payload` is the JSON-encoded `Shoe`.
@Model
final class ShoeEntity {
    @Attribute(.unique) var shoeID: UUID
    var addedAt: Date
    var isRetired: Bool
    var payload: Data

    init(shoeID: UUID, addedAt: Date, isRetired: Bool, payload: Data) {
        self.shoeID = shoeID
        self.addedAt = addedAt
        self.isRetired = isRetired
        self.payload = payload
    }
}

/// One single-value record of `ProfileRepository` (see `ProfileSettingKey`). `payload` is its JSON.
@Model
final class SettingEntity {
    @Attribute(.unique) var settingKey: String
    var payload: Data

    init(settingKey: String, payload: Data) {
        self.settingKey = settingKey
        self.payload = payload
    }
}

/// One drill completion. `payload` is the JSON-encoded `DrillCompletion`.
@Model
final class DrillCompletionEntity {
    @Attribute(.unique) var completionID: UUID
    var drillID: String
    var completedAt: Date
    var payload: Data

    init(completionID: UUID, drillID: String, completedAt: Date, payload: Data) {
        self.completionID = completionID
        self.drillID = drillID
        self.completedAt = completedAt
        self.payload = payload
    }
}
#endif
