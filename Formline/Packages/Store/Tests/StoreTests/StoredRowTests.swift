import Core
import XCTest
@testable import Store

/// The platform-neutral half of the SwiftData layer: how values become stored columns and payloads. The SwiftData
/// entities only copy these fields, so what is tested here is what ends up in the stores.
final class StoredRowTests: XCTestCase {
    func testSessionRowCopiesTheSortAndFilterColumnsOutOfTheAnalysis() throws {
        var session = Sample.session(1, capturedAt: Sample.date(123), view: .rear, environment: .treadmill, isArchived: true, note: "tempo day")
        session.videoFileName = "v.mov"
        session.poseTrackFileName = "p.json"
        session.thumbnailFileName = "t.jpg"

        let row = try SessionRow(session)

        XCTAssertEqual(row.sessionID, session.id)
        XCTAssertEqual(row.capturedAt, Sample.date(123))
        XCTAssertEqual(row.viewRaw, CameraView.rear.rawValue)
        XCTAssertEqual(row.environmentRaw, CaptureEnvironment.treadmill.rawValue)
        XCTAssertTrue(row.isArchived)
        XCTAssertEqual(row.videoFileName, "v.mov")
        XCTAssertEqual(row.poseTrackFileName, "p.json")
        XCTAssertEqual(row.thumbnailFileName, "t.jpg")
        XCTAssertEqual(row.note, "tempo day")
        XCTAssertEqual(try JSONDecoder().decode(SessionAnalysis.self, from: row.analysisPayload), session.analysis,
                       "the payload is the JSON-encoded SessionAnalysis")
        XCTAssertEqual(try row.storedSession(), session)
    }

    /// Payloads keep dates at full precision (the export dialect rounds to the millisecond, payloads must not).
    func testPayloadsRoundTripExactlyIncludingSubMillisecondDates() throws {
        let precise = Date(timeIntervalSinceReferenceDate: 801_234_567.123_456_7)
        let session = Sample.session(1, capturedAt: precise, createdAt: precise.addingTimeInterval(0.000_1))
        XCTAssertEqual(try SessionRow(session).storedSession(), session)

        let report = Sample.driftReport(1, start: precise)
        let payload = try PayloadCoding.encode(report)
        XCTAssertEqual(try PayloadCoding.decode(CachedDriftReport.self, from: payload, kind: .driftReport, id: "x"), report)
    }

    func testANonFiniteNumberDoesNotMakeARecordUnsaveable() throws {
        let series = WatchMetricSeries(workoutID: Sample.uuid(1), metric: .watchPower,
                                       samples: [TimedSample(t: 0, value: .infinity), TimedSample(t: 1, value: -.infinity)])
        let payload = try PayloadCoding.encode(series)
        XCTAssertEqual(try PayloadCoding.decode(WatchMetricSeries.self, from: payload, kind: .watchMetricCache, id: series.id), series)
    }

    func testAnUndecodablePayloadIsReportedAsCorruptWithItsRecord() {
        var row = SessionRow(sessionID: Sample.uuid(1), capturedAt: Sample.date(), viewRaw: "side", environmentRaw: "outdoor", isArchived: false,
                             videoFileName: nil, poseTrackFileName: nil, thumbnailFileName: nil, note: nil, analysisPayload: Data("{}".utf8))
        XCTAssertThrowsError(try row.storedSession()) { error in
            XCTAssertEqual(error as? StoreError, .corruptPayload(.session, id: Sample.uuid(1).uuidString))
        }
        row.analysisPayload = Data()
        XCTAssertThrowsError(try row.storedSession())
    }

    func testProfileSettingKeysMapOntoTheProfileRecordKinds() {
        XCTAssertEqual(ProfileSettingKey.runnerProfile.recordKind, .runnerProfile)
        for key in ProfileSettingKey.allCases where key != .runnerProfile {
            XCTAssertEqual(key.recordKind, .preferences)
        }
        XCTAssertEqual(Set(ProfileSettingKey.allCases.map(\.recordKind)), Set(RepositoryKind.profile.recordKinds))
        XCTAssertEqual(Set(ProfileSettingKey.allCases.map(\.rawValue)).count, ProfileSettingKey.allCases.count)
    }

    func testWatchSeriesKeyIsUniquePerWorkoutAndMetric() {
        let keys = [
            WatchMetricSeries.key(workoutID: Sample.uuid(1), metric: .watchCadence),
            WatchMetricSeries.key(workoutID: Sample.uuid(1), metric: .watchPower),
            WatchMetricSeries.key(workoutID: Sample.uuid(1), metric: .watchSpeed),
            WatchMetricSeries.key(workoutID: Sample.uuid(2), metric: .watchCadence),
        ]
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertEqual(Sample.watchSeries(1).id, WatchMetricSeries.key(workoutID: Sample.uuid(4001), metric: .watchCadence))
    }
}
