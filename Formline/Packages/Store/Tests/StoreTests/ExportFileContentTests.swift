import Core
import XCTest
@testable import Store

/// The export read the way a stranger would read it: as plain JSON and plain text, without Formline's own types.
final class ExportFileContentTests: XCTestCase {
    private static let painMarker = "ZZ-PAIN-REGION-MARKER"
    private static let painNoteMarker = "ZZ-PAIN-NOTE-MARKER"
    private static let displayNameMarker = "ZZ-RUNNER-NAME-MARKER"
    private static let timestampPattern = #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$"#

    private func makeFilledStore(in temp: TemporaryDirectory) async throws -> (RepositorySet, MediaStore) {
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        var session = Sample.session(1, capturedAt: Sample.date(100.25), note: "easy day")
        session.videoFileName = try await media.importFile(at: try temp.makeFile(named: "a.mov"), as: .video, sessionID: session.id)
        session.poseTrackFileName = try await media.savePoseTrack(Sample.poseTrack(), sessionID: session.id)
        session.thumbnailFileName = try await media.write(Data([1]), as: .thumbnail, sessionID: session.id)
        try await repositories.sessions.save(session)
        try await repositories.sessions.save(Sample.session(2, isArchived: true))
        try await repositories.shoes.save(Sample.shoe(1))
        try await repositories.profile.saveRunnerProfile(RunnerProfile(heightCm: 171, displayName: Self.displayNameMarker))
        try await repositories.profile.markFirstResultSeen()
        try await repositories.drillProgress.record(Sample.completion(1))
        let report = Sample.driftReport(1)
        try await repositories.healthCache.saveDriftReport(report)
        try await repositories.healthCache.setShoe(Sample.uuid(2001), forWorkout: report.workoutID)
        try await repositories.healthCache.saveWatchMetricSeries(Sample.watchSeries(1))
        try await repositories.painJournal.save(PainEntry(id: Sample.uuid(5001), date: Sample.date(7), region: Self.painMarker, side: .left,
                                                          intensity: 6, note: Self.painNoteMarker))
        try await repositories.painJournal.replacePatterns([StoredPainPattern(id: Sample.uuid(6001), computedAt: Sample.date(8), region: Self.painMarker,
                                                                              metric: .footLandingDistance, painEntryIDs: [Sample.uuid(5001)],
                                                                              sessionIDs: [Sample.uuid(1)])])
        return (repositories, media)
    }

    private func json(_ file: ExportFile, in folder: URL) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file.fileName)))
    }

    private func text(_ file: ExportFile, in folder: URL) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(file.fileName), encoding: .utf8)
    }

    /// Collects every value stored under a key, at any depth.
    private func values(forKeysMatching matches: (String) -> Bool, in node: Any, into found: inout [Any]) {
        if let object = node as? [String: Any] {
            for (key, value) in object {
                if matches(key) { found.append(value) }
                values(forKeysMatching: matches, in: value, into: &found)
            }
        } else if let array = node as? [Any] {
            for element in array { values(forKeysMatching: matches, in: element, into: &found) }
        }
    }

    /// Rule: personal health information lives apart. In an export that means the pain journal is in
    /// `pain-journal.json` only and HealthKit-derived records are in `health-cache.json` only.
    func testPainAndHealthDataAppearOnlyInTheirOwnFiles() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let (repositories, media) = try await makeFilledStore(in: temp)
        let folder = try await DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000)))
            .export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))
        let workoutID = Sample.uuid(4001).uuidString

        XCTAssertTrue(try text(.painJournal, in: folder).contains(Self.painMarker))
        XCTAssertTrue(try text(.painJournal, in: folder).contains(Self.painNoteMarker))
        XCTAssertTrue(try text(.healthCache, in: folder).contains(workoutID))
        XCTAssertTrue(try text(.profile, in: folder).contains(Self.displayNameMarker))
        for file in ExportFile.allCases where file != .painJournal {
            let contents = try text(file, in: folder)
            XCTAssertFalse(contents.contains(Self.painMarker), "\(file.fileName) contains pain journal data")
            XCTAssertFalse(contents.contains(Self.painNoteMarker), "\(file.fileName) contains pain journal data")
        }
        for file in ExportFile.allCases where file != .healthCache {
            XCTAssertFalse(try text(file, in: folder).contains(workoutID), "\(file.fileName) contains HealthKit-derived data")
        }
        for file in ExportFile.allCases where file != .profile {
            XCTAssertFalse(try text(file, in: folder).contains(Self.displayNameMarker), "\(file.fileName) contains the runner's name")
        }
    }

    /// Every date in every file is UTC ISO 8601 text to the millisecond, never a bare number.
    func testEveryDateInEveryFileIsMillisecondISO8601Text() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let (repositories, media) = try await makeFilledStore(in: temp)
        let folder = try await DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000)))
            .export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))
        let dateKeys: Set<String> = ["capturedAt", "createdAt", "completedAt", "computedAt", "cachedAt", "exportedAt", "addedAt", "retiredAt",
                                     "date", "start", "end"]
        var checked = 0
        for file in ExportFile.allCases where file != .readme {
            var found: [Any] = []
            values(forKeysMatching: { dateKeys.contains($0) }, in: try json(file, in: folder), into: &found)
            for value in found {
                let text = try XCTUnwrap(value as? String, "\(file.fileName): a date is stored as \(value), not as text")
                XCTAssertNotNil(text.range(of: Self.timestampPattern, options: .regularExpression), "\(file.fileName): \(text)")
                XCTAssertNotNil(ExportTimestamp.date(from: text), text)
                checked += 1
            }
        }
        // 2 sessions x (captured, analysed) + shoe added + drill completed + drift report (cached, workout start, workout end)
        // + pain entry + pain pattern + manifest.
        XCTAssertEqual(checked, 12, "a date field was added or lost; update the list of date keys")
        let sessions = try XCTUnwrap(try json(.sessions, in: folder) as? [[String: Any]])
        var capturedAt: [Any] = []
        values(forKeysMatching: { $0 == "capturedAt" }, in: sessions, into: &capturedAt)
        XCTAssertTrue(capturedAt.contains { $0 as? String == "2026-05-28T20:28:20.250Z" }, "the capture date keeps its milliseconds")
    }

    func testSessionsFileIsAPlainSortedPrettyPrintedArrayOfObjects() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let (repositories, media) = try await makeFilledStore(in: temp)
        let folder = try await DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000)))
            .export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))

        let sessions = try XCTUnwrap(try json(.sessions, in: folder) as? [[String: Any]])
        XCTAssertEqual(sessions.count, 2, "archived sessions are exported too")
        let newest = sessions[0]
        XCTAssertEqual(newest["note"] as? String, "easy day")
        XCTAssertEqual(newest["isArchived"] as? Bool, false)
        XCTAssertEqual(newest["videoFileName"] as? String, "\(Sample.uuid(1).uuidString).mov")
        let analysis = try XCTUnwrap(newest["analysis"] as? [String: Any])
        XCTAssertEqual(analysis["id"] as? String, Sample.uuid(1).uuidString)
        let metrics = try XCTUnwrap(analysis["metrics"] as? [[String: Any]])
        XCTAssertEqual(metrics.compactMap { $0["metric"] as? String }, ["S1", "S2", "S9"], "metrics are keyed by their catalog ids")
        XCTAssertNil(metrics[2]["value"], "a metric that was not reported has no value in the export either")
        XCTAssertNil(sessions[1]["videoFileName"], "a session without a video has no file name")

        let raw = try text(.sessions, in: folder)
        XCTAssertTrue(raw.hasPrefix("[\n  {\n    \"analysis\""), "pretty-printed, keys sorted")
        XCTAssertFalse(raw.contains("\\/"), "slashes are not escaped")
    }

    /// The manifest counts what is IN the export. Without media, the two media record kinds count zero and
    /// everything else is unchanged.
    func testManifestCountsOnlyWhatTheExportContains() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let (repositories, media) = try await makeFilledStore(in: temp)
        let exporter = DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000)))
        let parent = temp.url.appendingPathComponent("Exports", isDirectory: true)

        let completeFolder = try await exporter.export(into: parent)
        let numbersOnlyFolder = try await exporter.export(into: parent, options: ExportOptions(includeMedia: false))
        let complete = try XCTUnwrap(try json(.manifest, in: completeFolder) as? [String: Any])
        let numbersOnly = try XCTUnwrap(try json(.manifest, in: numbersOnlyFolder) as? [String: Any])

        let completeCounts = try XCTUnwrap(complete["recordCounts"] as? [String: Int])
        let numbersOnlyCounts = try XCTUnwrap(numbersOnly["recordCounts"] as? [String: Int])
        XCTAssertEqual(completeCounts["sessionVideo"], 1)
        XCTAssertEqual(completeCounts["poseTrack"], 1)
        XCTAssertEqual(complete["mediaFileCount"] as? Int, 3)
        XCTAssertEqual(complete["includesMedia"] as? Bool, true)

        XCTAssertEqual(numbersOnlyCounts["sessionVideo"], 0, "no video is in an export made without media")
        XCTAssertEqual(numbersOnlyCounts["poseTrack"], 0)
        XCTAssertEqual(numbersOnly["mediaFileCount"] as? Int, 0)
        XCTAssertEqual(numbersOnly["includesMedia"] as? Bool, false)
        XCTAssertEqual(Set(numbersOnlyCounts.keys), Set(RecordKind.allCases.map(\.rawValue)))
        for kind in RecordKind.allCases where RepositoryKind.holder(of: kind) != .media {
            XCTAssertEqual(numbersOnlyCounts[kind.rawValue], completeCounts[kind.rawValue], "\(kind)")
            XCTAssertGreaterThan(completeCounts[kind.rawValue] ?? 0, 0, "the fixture stores at least one \(kind)")
        }
        // The stored media are untouched either way.
        let stored = try await media.allFiles()
        XCTAssertEqual(stored.count, 3)
    }

    /// Rule: "When anything fails, the partly written folder is removed again and the error is rethrown."
    /// And an earlier, finished export is never touched.
    func testAFailedExportRemovesItsOwnPartialFolderAndNothingElse() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let (repositories, media) = try await makeFilledStore(in: temp)
        let parent = temp.url.appendingPathComponent("Exports", isDirectory: true)
        let finished = try await DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000))).export(into: parent)
        let finishedBefore = try DirectorySnapshot(of: finished)

        let failing = RepositorySet(sessions: repositories.sessions, shoes: repositories.shoes, profile: UnreadableProfileRepository(),
                                    drillProgress: repositories.drillProgress, healthCache: repositories.healthCache,
                                    painJournal: repositories.painJournal, flags: Sample.painFlags)
        do {
            _ = try await DataExporter(repositories: failing, media: media, clock: ManualDateProvider(Sample.date(6000))).export(into: parent)
            XCTFail("the export must fail when a repository cannot be read")
        } catch {
            XCTAssertTrue(error is UnreadableProfileRepository.Unreadable)
        }

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path), [finished.lastPathComponent],
                       "the failed export left a folder behind, or took the finished one with it")
        XCTAssertEqual(try DirectorySnapshot(of: finished), finishedBefore)
        let stored = try await media.allFiles()
        XCTAssertEqual(stored.count, 3, "a failed export changes nothing in the stores")
    }

    #if os(iOS)
    /// Privacy default: an export holds personal health information, so its folder stays out of device backups.
    func testTheExportFolderIsExcludedFromDeviceBackups() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let (repositories, media) = try await makeFilledStore(in: temp)
        let folder = try await DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000)))
            .export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))
        let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }
    #endif
}

/// Test double: a profile repository that cannot be read (sessions and shoes are exported before it is asked).
private actor UnreadableProfileRepository: ProfileRepository {
    struct Unreadable: Error {}

    func runnerProfile() throws -> RunnerProfile { throw Unreadable() }
    func saveRunnerProfile(_ profile: RunnerProfile) {}
    func displayPreferences() throws -> DisplayPreferences { throw Unreadable() }
    func saveDisplayPreferences(_ preferences: DisplayPreferences) {}
    func onboardingState() throws -> OnboardingState { throw Unreadable() }
    func saveOnboardingState(_ state: OnboardingState) {}
    func hasSeenFirstResult() throws -> Bool { throw Unreadable() }
    func markFirstResultSeen() {}
    func recordCounts() -> [RecordKind: Int] { [.runnerProfile: 0, .preferences: 0] }
    func deleteAll() {}
}
