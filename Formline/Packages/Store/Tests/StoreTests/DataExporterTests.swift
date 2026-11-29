import Core
import XCTest
@testable import Store

final class DataExporterTests: XCTestCase {
    private struct Fixture {
        let repositories: RepositorySet
        let media: MediaStore
        let sessions: [StoredSession]
        let shoes: [Shoe]
        let profile: RunnerProfile
        let preferences: ExportedPreferences
        let completions: [DrillCompletion]
        let healthCache: ExportedHealthCache
        let painJournal: ExportedPainJournal
    }

    /// Fills every repository and the media folder. Dates are whole seconds, so they survive the export exactly.
    private func makeFixture(in temp: TemporaryDirectory) async throws -> Fixture {
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))

        var first = Sample.session(1, capturedAt: Sample.date(100), shoeID: Sample.uuid(2001), note: "Felt smooth / relaxed")
        first.videoFileName = try await media.importFile(at: try temp.makeFile(named: "one.mov", contents: "video-one"), as: .video, sessionID: first.id)
        first.poseTrackFileName = try await media.savePoseTrack(Sample.poseTrack(), sessionID: first.id)
        first.thumbnailFileName = try await media.write(Data([1, 2, 3]), as: .thumbnail, sessionID: first.id)
        let second = Sample.session(2, capturedAt: Sample.date(0), view: .rear, environment: .treadmill, isArchived: true)
        try await repositories.sessions.save(first)
        try await repositories.sessions.save(second)

        let shoes = [Sample.shoe(2, addedAt: Sample.date(50), retiredAt: Sample.date(90)), Sample.shoe(1, addedAt: Sample.date(10))]
        for shoe in shoes { try await repositories.shoes.save(shoe) }

        let profile = RunnerProfile(heightCm: 168, legLengthCmOverride: nil, displayName: "Maya")
        try await repositories.profile.saveRunnerProfile(profile)
        let display = DisplayPreferences(units: .imperial, angleConvention: .included, prefersDetailedResults: true)
        try await repositories.profile.saveDisplayPreferences(display)
        var onboarding = OnboardingState()
        onboarding.markCompleted(.welcome)
        onboarding.finish(at: Sample.date(5))
        try await repositories.profile.saveOnboardingState(onboarding)
        try await repositories.profile.markFirstResultSeen()

        let completions = [Sample.completion(2, completedAt: Sample.date(300), sessionID: first.id), Sample.completion(1, completedAt: Sample.date(200))]
        for completion in completions { try await repositories.drillProgress.record(completion) }

        let report = Sample.driftReport(1, start: Sample.date(1000))
        try await repositories.healthCache.saveDriftReport(report)
        try await repositories.healthCache.setShoe(Sample.uuid(2001), forWorkout: report.workoutID)
        let series = Sample.watchSeries(1)
        try await repositories.healthCache.saveWatchMetricSeries(series)

        let entry = Sample.painEntry(1, date: Sample.date(400))
        try await repositories.painJournal.save(entry)
        let pattern = Sample.painPattern(1, computedAt: Sample.date(450))
        try await repositories.painJournal.replacePatterns([pattern])

        return Fixture(
            repositories: repositories, media: media, sessions: [first, second], shoes: shoes, profile: profile,
            preferences: ExportedPreferences(display: display, onboarding: onboarding, hasSeenFirstResult: true), completions: completions,
            healthCache: ExportedHealthCache(driftReports: [report], workoutShoeTags: [WorkoutShoeTag(workoutID: report.workoutID, shoeID: Sample.uuid(2001))],
                                             watchMetricSeries: [series]),
            painJournal: ExportedPainJournal(entries: [entry], patterns: [pattern])
        )
    }

    private func decode<Value: Decodable>(_ type: Value.Type, _ file: ExportFile, in folder: URL) throws -> Value {
        try ExportCoding.makeDecoder().decode(type, from: Data(contentsOf: folder.appendingPathComponent(file.fileName)))
    }

    func testExportWritesEveryFileIntoANewLocalFolder() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let exporter = DataExporter(repositories: fixture.repositories, media: fixture.media, clock: ManualDateProvider(Sample.date(5000)))
        let parent = temp.url.appendingPathComponent("Exports", isDirectory: true)

        let folder = try await exporter.export(into: parent)

        XCTAssertTrue(folder.isFileURL, "an export is a local folder, nothing else")
        XCTAssertEqual(folder.deletingLastPathComponent().standardizedFileURL.path, parent.standardizedFileURL.path)
        XCTAssertEqual(folder.lastPathComponent, "Formline-Export-20260528-215000")
        for file in ExportFile.allCases {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(file.fileName).path), "\(file.fileName) is missing")
        }
        let topLevel = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(topLevel, (ExportFile.allCases.map(\.fileName) + [ExportFile.mediaDirectoryName]).sorted(), "nothing unexplained is written")
    }

    func testExportedFilesDecodeBackToEqualValues() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let exporter = DataExporter(repositories: fixture.repositories, media: fixture.media, clock: ManualDateProvider(Sample.date(5000)))

        let folder = try await exporter.export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))

        XCTAssertEqual(try decode([StoredSession].self, .sessions, in: folder), fixture.sessions, "archived sessions are exported too")
        XCTAssertEqual(try decode([Shoe].self, .shoes, in: folder), fixture.shoes)
        XCTAssertEqual(try decode(RunnerProfile.self, .profile, in: folder), fixture.profile)
        XCTAssertEqual(try decode(ExportedPreferences.self, .preferences, in: folder), fixture.preferences)
        XCTAssertEqual(try decode([DrillCompletion].self, .drillProgress, in: folder), fixture.completions)
        XCTAssertEqual(try decode(ExportedHealthCache.self, .healthCache, in: folder), fixture.healthCache)
        XCTAssertEqual(try decode(ExportedPainJournal.self, .painJournal, in: folder), fixture.painJournal)

        let manifest = try decode(ExportManifest.self, .manifest, in: folder)
        XCTAssertEqual(manifest.formatVersion, ExportFile.formatVersion)
        XCTAssertEqual(manifest.exportedAt, Sample.date(5000))
        XCTAssertTrue(manifest.includesMedia)
        XCTAssertEqual(manifest.mediaFileCount, 3)
        XCTAssertEqual(Set(manifest.recordCounts.keys), Set(RecordKind.allCases.map(\.rawValue)), "every record kind is accounted for")
        XCTAssertEqual(manifest.recordCounts, [
            "session": 2, "sessionVideo": 1, "poseTrack": 1, "shoe": 2, "runnerProfile": 1, "preferences": 3, "drillProgress": 2,
            "workoutShoeTag": 1, "driftReport": 1, "watchMetricCache": 1, "painEntry": 1, "painPattern": 1,
        ])
    }

    func testExportCopiesTheMediaAndLeavesTheOriginals() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let exporter = DataExporter(repositories: fixture.repositories, media: fixture.media, clock: ManualDateProvider(Sample.date(5000)))

        let folder = try await exporter.export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))

        let exportedMedia = folder.appendingPathComponent(ExportFile.mediaDirectoryName, isDirectory: true)
        let session = fixture.sessions[0]
        let video = exportedMedia.appendingPathComponent("Videos/\(try XCTUnwrap(session.videoFileName))")
        XCTAssertEqual(try String(contentsOf: video, encoding: .utf8), "video-one")
        let sidecar = exportedMedia.appendingPathComponent("PoseTracks/\(try XCTUnwrap(session.poseTrackFileName))")
        XCTAssertEqual(try JSONDecoder().decode(PoseTrack.self, from: Data(contentsOf: sidecar)), Sample.poseTrack())
        let thumbnail = exportedMedia.appendingPathComponent("Thumbnails/\(try XCTUnwrap(session.thumbnailFileName))")
        XCTAssertEqual(try Data(contentsOf: thumbnail), Data([1, 2, 3]))
        let originals = try await fixture.media.allFiles()
        XCTAssertEqual(originals.count, 3)
    }

    func testExportWithoutMediaSaysSoAndCopiesNoFiles() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let exporter = DataExporter(repositories: fixture.repositories, media: fixture.media, clock: ManualDateProvider(Sample.date(5000)))

        let folder = try await exporter.export(into: temp.url.appendingPathComponent("Exports", isDirectory: true), options: ExportOptions(includeMedia: false))

        let mediaFolder = folder.appendingPathComponent(ExportFile.mediaDirectoryName, isDirectory: true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: mediaFolder.path), [])
        let manifest = try decode(ExportManifest.self, .manifest, in: folder)
        XCTAssertFalse(manifest.includesMedia)
        XCTAssertEqual(manifest.mediaFileCount, 0)
        let readme = try String(contentsOf: folder.appendingPathComponent(ExportFile.readme.fileName), encoding: .utf8)
        XCTAssertTrue(readme.contains("Not included"))
        XCTAssertFalse(readme.contains("Videos/"))
    }

    func testReadmeExplainsEveryFileAndPassesTheCopyLint() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let exporter = DataExporter(repositories: fixture.repositories, media: fixture.media, clock: ManualDateProvider(Sample.date(5000)))

        let folder = try await exporter.export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))
        let readme = try String(contentsOf: folder.appendingPathComponent(ExportFile.readme.fileName), encoding: .utf8)

        for file in ExportFile.allCases {
            XCTAssertTrue(readme.contains(file.fileName), "the README must explain \(file.fileName)")
            XCTAssertFalse(file.explanation.isEmpty)
            XCTAssertEqual(CopySafety.violations(in: file.explanation), [], file.fileName)
        }
        XCTAssertTrue(readme.contains("\(ExportFile.mediaDirectoryName)/"))
        for kind in MediaKind.allCases {
            XCTAssertTrue(readme.contains("\(kind.directoryName)/"), "the README must explain \(kind.directoryName)")
        }
        XCTAssertTrue(readme.contains("2026-05-28T21:50:00.000Z"))
        XCTAssertTrue(readme.contains("sent nothing anywhere"))
        XCTAssertTrue(readme.contains(ExportReadme.painNote), "the pain banner goes wherever pain data goes")
        XCTAssertEqual(CopySafety.violations(in: readme), [])
        XCTAssertEqual(CopySafety.violations(in: ExportReadme.painNote), [])
    }

    func testExportingTwiceInTheSameSecondMakesTwoFolders() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let exporter = DataExporter(repositories: fixture.repositories, media: fixture.media, clock: ManualDateProvider(Sample.date(5000)))
        let parent = temp.url.appendingPathComponent("Exports", isDirectory: true)

        let first = try await exporter.export(into: parent)
        let second = try await exporter.export(into: parent)

        XCTAssertEqual(first.lastPathComponent, "Formline-Export-20260528-215000")
        XCTAssertEqual(second.lastPathComponent, "Formline-Export-20260528-215000-2")
        XCTAssertEqual(try decode([StoredSession].self, .sessions, in: second), fixture.sessions)
    }

    func testExportOfAnEmptyStoreStillWritesEveryFile() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repositories = RepositorySet.inMemory()
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let exporter = DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(0)))

        let folder = try await exporter.export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))

        XCTAssertEqual(try decode([StoredSession].self, .sessions, in: folder), [])
        XCTAssertEqual(try decode(RunnerProfile.self, .profile, in: folder), RunnerProfile())
        XCTAssertEqual(try decode(ExportedPreferences.self, .preferences, in: folder),
                       ExportedPreferences(display: DisplayPreferences(), onboarding: .notStarted, hasSeenFirstResult: false))
        XCTAssertEqual(try decode(ExportedPainJournal.self, .painJournal, in: folder), ExportedPainJournal(entries: [], patterns: []))
        let manifest = try decode(ExportManifest.self, .manifest, in: folder)
        XCTAssertEqual(manifest.recordCounts.values.reduce(0, +), 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: media.root.path), "exporting must not create the media folder")
    }

    /// Dates in an export are text to the millisecond (documented in the README); tolerance 0.000501 s.
    func testExportDatesAreISO8601TextAccurateToTheMillisecond() throws {
        let precise = Date(timeIntervalSince1970: 1_780_000_000.123_456)
        let entry = PainEntry(id: Sample.uuid(1), date: precise, region: "left knee", intensity: 3)
        let data = try ExportCoding.makeEncoder().encode([entry])
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"2026-05-28T20:26:40.123Z\""))
        let decoded = try ExportCoding.makeDecoder().decode([PainEntry].self, from: data)
        XCTAssertEqual(decoded[0].date.timeIntervalSince1970, precise.timeIntervalSince1970, accuracy: 0.000_501)
        XCTAssertThrowsError(try ExportCoding.makeDecoder().decode([Date].self, from: Data("[\"yesterday\"]".utf8)))
    }
}
