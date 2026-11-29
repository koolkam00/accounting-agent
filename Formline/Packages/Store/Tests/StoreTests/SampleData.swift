import Core
import Foundation
@testable import Store

/// Small local factories for test values. Everything is deterministic: fixed ids, fixed whole-second dates.
enum Sample {
    static func uuid(_ number: Int) -> UUID {
        let digits = String(number)
        return UUID(uuidString: "00000000-0000-0000-0000-" + String(repeating: "0", count: 12 - digits.count) + digits)!
    }

    /// 2026-05-28T20:26:40Z plus `seconds`.
    static func date(_ seconds: TimeInterval = 0) -> Date {
        Date(timeIntervalSince1970: 1_780_000_000 + seconds)
    }

    static func capture(_ number: Int, capturedAt: Date, view: CameraView = .side, environment: CaptureEnvironment = .outdoor,
                        shoeID: UUID? = nil) -> CaptureMetadata {
        CaptureMetadata(
            id: uuid(1000 + number), capturedAt: capturedAt, view: view, environment: environment, nominalFPS: 240,
            resolution: PixelSize(width: 1920, height: 1080), durationSeconds: 10,
            treadmillBeltSpeedMetersPerSecond: environment == .treadmill ? 3.3 : nil,
            calibration: StandingCalibration(ankleToNosePixels: 620, legLengthPixels: 330),
            quality: CaptureQuality(perpendicularity: 0.9, frameRate: 1, runnerSize: 0.8, steadiness: 0.95),
            fingerprint: CaptureFingerprint(view: view, environment: environment, fpsTier: .fps240, nearSide: .left),
            fatigueState: .fresh, shoeID: shoeID
        )
    }

    static func analysis(_ number: Int, capturedAt: Date = date(), createdAt: Date? = nil, view: CameraView = .side,
                         environment: CaptureEnvironment = .outdoor, shoeID: UUID? = nil) -> SessionAnalysis {
        let contact = GaitEvent(kind: .initialContact, side: .left, frameIndex: 10, time: 0.04, keypointConfidence: 0.9)
        let toeOff = GaitEvent(kind: .toeOff, side: .left, frameIndex: 60, time: 0.25, keypointConfidence: 0.85)
        let gait = GaitAnalysis(
            events: [contact, toeOff],
            steps: [Step(index: 0, side: .left, isNearSide: true, initialContact: contact, toeOff: toeOff)],
            passes: [RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: 2399, direction: .leftToRight, nearSide: .left)],
            scale: ScaleEstimate(metersPerPixel: 0.0027, method: .standingHeight, relativeUncertainty: 0.04),
            speedMetersPerSecond: 3.4, speedSource: .overgroundTracked, legLengthPixels: 330, rejectedFrameIndices: [7]
        )
        let cadence = MetricValue(
            metric: .cadence, value: 172, interval95: ValueInterval(lower: 170, upper: 174), iqr: 2, validStepCount: 12,
            confidence: ConfidenceAssessment(tier: .high, score: 0.82,
                                             components: ConfidenceComponents(keypoints: 0.9, steps: 1, capture: 0.9, consistency: 0.8)),
            band: AppliedBand(primary: ValueInterval(lower: 162, upper: 180), source: .population, grades: [.c]), status: .typical
        )
        let landing = MetricValue(
            metric: .footLandingDistance, value: 31, secondaryValue: 28, validStepCount: 6,
            confidence: ConfidenceAssessment(tier: .low, uncappedTier: .medium, score: 0.55, reasons: [.noFootModel]),
            annotations: [.ankleFallback, .flaggedOverstride]
        )
        return SessionAnalysis(
            id: uuid(number), createdAt: createdAt ?? capturedAt.addingTimeInterval(30),
            capture: capture(number, capturedAt: capturedAt, view: view, environment: environment, shoeID: shoeID),
            version: AnalysisVersion(pipeline: 1, gait: 1, metrics: 1, bands: 1, poseModel: "vision-body-2d"),
            gait: gait, metrics: [cadence, landing, .notReported(.footStrikeAngle, reasons: [.noFootModel])],
            focus: FocusSelection(state: .nothingStandsOut), warnings: [.footModelUnavailable]
        )
    }

    static func session(_ number: Int, capturedAt: Date = date(), createdAt: Date? = nil, view: CameraView = .side,
                        environment: CaptureEnvironment = .outdoor, shoeID: UUID? = nil, isArchived: Bool = false,
                        note: String? = nil) -> StoredSession {
        StoredSession(analysis: analysis(number, capturedAt: capturedAt, createdAt: createdAt, view: view, environment: environment, shoeID: shoeID),
                      note: note, isArchived: isArchived)
    }

    static func shoe(_ number: Int, addedAt: Date = date(), retiredAt: Date? = nil, nickname: String? = nil) -> Shoe {
        Shoe(id: uuid(2000 + number), brand: "Brand", model: "Model \(number)", nickname: nickname, role: .trainer,
             addedAt: addedAt, retiredAt: retiredAt, startingKilometers: 12.5)
    }

    static func completion(_ number: Int, drillID: String = "a-skip", completedAt: Date = date(), sessionID: UUID? = nil) -> DrillCompletion {
        DrillCompletion(id: uuid(3000 + number), drillID: drillID, completedAt: completedAt, sessionID: sessionID)
    }

    static func workout(_ number: Int, start: Date = date()) -> WorkoutSummary {
        WorkoutSummary(id: uuid(4000 + number), start: start, end: start.addingTimeInterval(3600), distanceMeters: 12_000, kind: .outdoorRun)
    }

    static func driftReport(_ number: Int, start: Date = date(), algorithmVersion: Int = 1) -> CachedDriftReport {
        let estimate = DriftEstimate(metric: .watchGroundContactTime, drift: 14, interval95: ValueInterval(lower: 6, upper: 22),
                                     typicalDrift: 6, similarRunCount: 4, sampleCount: 720, gradeAdjusted: true)
        let unavailable = DriftEstimate(metric: .watchVerticalOscillation, drift: nil, sampleCount: 12, unavailableReason: .tooFewSamples)
        return CachedDriftReport(report: DriftReport(workout: workout(number, start: start), estimates: [estimate, unavailable]),
                                 algorithmVersion: algorithmVersion, cachedAt: start.addingTimeInterval(4000))
    }

    static func watchSeries(_ number: Int, metric: MetricID = .watchCadence) -> WatchMetricSeries {
        WatchMetricSeries(workoutID: uuid(4000 + number), metric: metric,
                          samples: [TimedSample(t: 0, value: 170), TimedSample(t: 60, value: 171.5), TimedSample(t: 120, value: 169)])
    }

    static func painEntry(_ number: Int, date: Date = date(), region: String = "left knee") -> PainEntry {
        PainEntry(id: uuid(5000 + number), date: date, region: region, side: .left, intensity: 4, note: "after the long run")
    }

    static func painPattern(_ number: Int, computedAt: Date = date()) -> StoredPainPattern {
        StoredPainPattern(id: uuid(6000 + number), computedAt: computedAt, region: "left knee", side: .left, metric: .footLandingDistance,
                          painEntryIDs: [uuid(5001), uuid(5002)], sessionIDs: [uuid(1), uuid(2)])
    }

    static func poseTrack() -> PoseTrack {
        let frames = (0..<3).map { index in
            PoseFrame(index: index, timestamp: Double(index) / 240, joints: [
                .leftHip: Keypoint(x: 100 + Double(index), y: 400, confidence: 0.9),
                .leftKnee: Keypoint(x: 104 + Double(index), y: 560, confidence: 0.85),
                .leftAnkle: Keypoint(x: 98 + Double(index), y: 720, confidence: 0.8),
            ])
        }
        return PoseTrack(frames: frames, nominalFPS: 240, imageSize: PixelSize(width: 1920, height: 1080), hasFootKeypoints: false, source: .synthetic)
    }

    static let painFlags = FeatureFlags(overrides: [.painJournal: true, .painPatterns: true])
}

/// A unique folder under the system temporary directory. Every test that makes one removes it again.
struct TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("FormlineStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    }

    /// Writes a small file to import and returns its URL.
    func makeFile(named name: String, contents: String = "clip-bytes") throws -> URL {
        let incoming = url.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true, attributes: nil)
        let file = incoming.appendingPathComponent(name, isDirectory: false)
        try Data(contents.utf8).write(to: file)
        return file
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
