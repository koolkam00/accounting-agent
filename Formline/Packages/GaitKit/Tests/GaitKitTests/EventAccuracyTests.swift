import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Event timing against SyntheticRunner ground truth over the grid
/// fps {60, 120, 240} × {treadmill, outdoor out-and-back} × 7 presets × foot keypoints {on, off}.
///
/// Errors are detected − truth for every detected event that has a truth event of the same foot and kind within
/// 120 ms. Bounds are asserted on the mean absolute error and on the worst case, in milliseconds AND in frames,
/// per frame rate and per keypoint mode. "Clean" pools typical, overstrider, forefoot, slow, fast and the 10°
/// yawed camera; the noisy preset (2.5 px keypoint noise, 1.5× on the far side, 2 % joint and 1 % frame
/// dropout, three seeds) has its own, looser bounds.
final class EventAccuracyTests: XCTestCase {
    struct Bound {
        var meanAbsoluteMs: Double
        var worstMs: Double
        var meanAbsoluteFrames: Double
        var worstFrames: Double
    }

    /// Bounds in milliseconds are the same at every frame rate (the smoothing window spans the same time); the
    /// frame bounds follow from them: frames = ms × fps ÷ 1000, rounded up to 0.05.
    static func bound(meanAbsoluteMs: Double, worstMs: Double, fps: Double) -> Bound {
        func frames(_ ms: Double) -> Double { (ms * fps / 1000 * 20).rounded(.up) / 20 }
        return Bound(meanAbsoluteMs: meanAbsoluteMs, worstMs: worstMs, meanAbsoluteFrames: frames(meanAbsoluteMs), worstFrames: frames(worstMs))
    }

    // Ankle-only mode (what ships in the MVP). Measured: IC MAE 3.6–4.0 ms, worst 11.3 ms; TO MAE 10.8–11.2 ms,
    // worst 30.0 ms (the overstrider, +29 ms).
    static func ankleContact(fps: Double) -> Bound { bound(meanAbsoluteMs: 6, worstMs: 15, fps: fps) }       // ≤ 0.9 / 1.8 / 3.6 frames worst
    static func ankleToeOff(fps: Double) -> Bound { bound(meanAbsoluteMs: 14, worstMs: 36, fps: fps) }       // ≤ 2.2 / 4.35 / 8.65 frames worst
    // Noisy preset, ankle mode. Measured: IC MAE 1.9–5.8 ms, worst 28.7 ms; TO MAE 10.6–11.0 ms, worst 24.9 ms.
    static func noisyAnkleContact(fps: Double) -> Bound { bound(meanAbsoluteMs: 9, worstMs: 45, fps: fps) }
    static func noisyAnkleToeOff(fps: Double) -> Bound { bound(meanAbsoluteMs: 16, worstMs: 45, fps: fps) }

    // FootPose mode. Measured: IC MAE 3.5–4.9 ms, worst 10.6 ms; TO MAE 3.7–4.1 ms, worst 9.3 ms.
    static func footContact(fps: Double) -> Bound { bound(meanAbsoluteMs: 7, worstMs: 15, fps: fps) }
    static func footToeOff(fps: Double) -> Bound { bound(meanAbsoluteMs: 7, worstMs: 17, fps: fps) }
    // Noisy preset, FootPose mode. Measured: IC MAE 2.0–7.0 ms, worst 46.5 ms; TO MAE 9.1–13.9 ms, worst 54.0 ms
    // (the 0.5 leg-lengths/s threshold is close to the toe's real rise speed, so noise delays the crossing).
    static func noisyFootContact(fps: Double) -> Bound { bound(meanAbsoluteMs: 11, worstMs: 75, fps: fps) }
    static func noisyFootToeOff(fps: Double) -> Bound { bound(meanAbsoluteMs: 20, worstMs: 85, fps: fps) }

    private func assertWithin(_ comparison: EventComparison, _ bound: Bound, fps: Double, _ label: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        let framesPerMs = fps / 1000
        XCTAssertGreaterThan(comparison.count, 20, "\(label): too few events to judge", file: file, line: line)
        XCTAssertLessThanOrEqual(comparison.meanAbsoluteMs, bound.meanAbsoluteMs, "\(label): mean absolute error (ms)", file: file, line: line)
        XCTAssertLessThanOrEqual(comparison.worstMs, bound.worstMs, "\(label): worst case (ms)", file: file, line: line)
        XCTAssertLessThanOrEqual(comparison.meanAbsoluteMs * framesPerMs, bound.meanAbsoluteFrames, "\(label): mean absolute error (frames)", file: file, line: line)
        XCTAssertLessThanOrEqual(comparison.worstMs * framesPerMs, bound.worstFrames, "\(label): worst case (frames)", file: file, line: line)
    }

    private func checkGrid(footKeypoints: Bool, contact: (Double) -> Bound, toeOff: (Double) -> Bound,
                           noisyContact: (Double) -> Bound, noisyToeOff: (Double) -> Bound) throws {
        let cells = try AccuracyGrid.cells(footKeypoints: footKeypoints)
        XCTAssertEqual(cells.count, 2 * 3 * 7)
        print(AccuracyGrid.table(cells, title: "GaitKit event timing vs synthetic ground truth"))
        print(AccuracyGrid.perPresetTable(cells, title: "per preset"))
        for environment in SyntheticClips.environments {
            for fps in SyntheticClips.frameRates {
                let group = cells.filter { $0.environment == environment && $0.fps == fps }
                let label = "\(footKeypoints ? "FootPose" : "ankle") \(environment.rawValue) \(Int(fps)) fps"
                let clean = group.filter { !$0.isNoisy }
                assertWithin(AccuracyGrid.pooled(clean, .initialContact), contact(fps), fps: fps, "\(label) clean IC")
                assertWithin(AccuracyGrid.pooled(clean, .toeOff), toeOff(fps), fps: fps, "\(label) clean TO")
                let noisy = group.filter(\.isNoisy)
                assertWithin(AccuracyGrid.pooled(noisy, .initialContact), noisyContact(fps), fps: fps, "\(label) noisy IC")
                assertWithin(AccuracyGrid.pooled(noisy, .toeOff), noisyToeOff(fps), fps: fps, "\(label) noisy TO")
            }
        }
    }

    func testAnkleOnlyEventTimingIsWithinBoundsAtEveryFrameRate() throws {
        try checkGrid(footKeypoints: false, contact: Self.ankleContact, toeOff: Self.ankleToeOff,
                      noisyContact: Self.noisyAnkleContact, noisyToeOff: Self.noisyAnkleToeOff)
    }

    func testFootKeypointEventTimingIsWithinBoundsAtEveryFrameRate() throws {
        try checkGrid(footKeypoints: true, contact: Self.footContact, toeOff: Self.footToeOff,
                      noisyContact: Self.noisyFootContact, noisyToeOff: Self.noisyFootToeOff)
    }

    /// The frame bounds the functions above produce, spelled out.
    func testFrameBoundsFollowFromTheMillisecondBounds() {
        XCTAssertEqual(Self.ankleContact(fps: 60).worstFrames, 0.9, accuracy: 1e-9)
        XCTAssertEqual(Self.ankleContact(fps: 120).worstFrames, 1.8, accuracy: 1e-9)
        XCTAssertEqual(Self.ankleContact(fps: 240).worstFrames, 3.6, accuracy: 1e-9)
        XCTAssertEqual(Self.ankleContact(fps: 60).meanAbsoluteFrames, 0.4, accuracy: 1e-9)
        XCTAssertEqual(Self.ankleToeOff(fps: 60).worstFrames, 2.2, accuracy: 1e-9)
        XCTAssertEqual(Self.ankleToeOff(fps: 240).worstFrames, 8.65, accuracy: 1e-9)
        XCTAssertEqual(Self.footToeOff(fps: 240).worstFrames, 4.1, accuracy: 1e-9)
    }

    // MARK: Per-preset bias in ankle-only mode (the honest picture)

    /// Ankle-only contact bias depends on how the foot lands. Per preset, mean error within stated limits:
    /// typical/fast/yawed within ±4 ms, forefoot −7…+1 ms, slow +2…+10 ms, overstrider +6…+15 ms.
    func testAnkleOnlyContactBiasPerPreset() throws {
        let limits: [String: ClosedRange<Double>] = [
            "typical": -4...4, "fast": -4...4, "yawed": -4...4, "forefoot": -7...1, "slow": 2...10, "overstrider": 6...15,
        ]
        for cell in try AccuracyGrid.cells(footKeypoints: false) where !cell.isNoisy {
            let limit = try XCTUnwrap(limits[cell.preset])
            XCTAssertTrue(limit.contains(cell.contact.meanMs),
                          "\(cell.preset) \(cell.environment.rawValue) \(cell.fps) fps: IC bias \(cell.contact.meanMs) ms outside \(limit)")
        }
    }

    /// Ankle-only toe-off bias per preset: typical/yawed −15…−6 ms, fast −11…−2 ms, forefoot −1…+8 ms,
    /// slow +2…+12 ms, overstrider +24…+35 ms.
    func testAnkleOnlyToeOffBiasPerPreset() throws {
        let limits: [String: ClosedRange<Double>] = [
            "typical": -15...(-6), "yawed": -15...(-6), "fast": -11...(-2), "forefoot": -1...8, "slow": 2...12, "overstrider": 24...35,
        ]
        for cell in try AccuracyGrid.cells(footKeypoints: false) where !cell.isNoisy {
            let limit = try XCTUnwrap(limits[cell.preset])
            XCTAssertTrue(limit.contains(cell.toeOff.meanMs),
                          "\(cell.preset) \(cell.environment.rawValue) \(cell.fps) fps: TO bias \(cell.toeOff.meanMs) ms outside \(limit)")
        }
    }

    // MARK: What the refinements buy (ankle-only mode)

    /// "The ankle's vertical minimum lags true initial contact": timing the contact where the ankle has settled
    /// (band 0 disables the walk-back) reads 25–75 ms late on every preset; the default is within 15 ms.
    func testAnkleVerticalMinimumAloneLagsInitialContact() throws {
        var settledOnly = GaitConfiguration()
        settledOnly.contactHeightLegLengths = 0
        var lines: [String] = ["", "=== ankle-only IC, timed at the ankle's vertical minimum (no walk-back) ==="]
        for preset in SyntheticClips.presets where !preset.isNoisy {
            let run = try SyntheticClips.run(SyntheticClips.config(preset.config, fps: 240, environment: .treadmill, footKeypoints: false))
            let literal = EventComparison.compare(.initialContact, analysis: SyntheticClips.analyze(run, configuration: settledOnly), run: run)
            let refined = EventComparison.compare(.initialContact, analysis: SyntheticClips.analyze(run), run: run)
            lines.append(String(format: "%@: vertical minimum %+6.1f ms, default %+6.1f ms",
                                preset.name.padding(toLength: 11, withPad: " ", startingAt: 0), literal.meanMs, refined.meanMs))
            XCTAssertGreaterThan(literal.meanMs, 25, preset.name)
            XCTAssertLessThan(literal.meanMs, 75, preset.name)
            XCTAssertLessThan(abs(refined.meanMs), 15, preset.name)
            XCTAssertLessThan(abs(refined.meanMs), literal.meanMs - 15, "\(preset.name): the horizontal criterion removes most of the lag")
        }
        print(lines.joined(separator: "\n"))
    }

    /// The literal spec rule on the ankle ("vertical velocity exceeds 0.5 leg-lengths/s after ≥ 80 ms of stance")
    /// fires at heel-off: 60–130 ms before the toe leaves. The refined default is within 36 ms.
    func testLiteralAnkleToeOffRuleFiresAtHeelOff() throws {
        var literalRule = GaitConfiguration()
        literalRule.refinesAnkleToeOffWithForwardSpeed = false
        var lines: [String] = ["", "=== ankle-only TO, literal spec rule vs refined default ==="]
        for preset in SyntheticClips.presets where !preset.isNoisy {
            let run = try SyntheticClips.run(SyntheticClips.config(preset.config, fps: 240, environment: .treadmill, footKeypoints: false))
            let literal = EventComparison.compare(.toeOff, analysis: SyntheticClips.analyze(run, configuration: literalRule), run: run)
            let refined = EventComparison.compare(.toeOff, analysis: SyntheticClips.analyze(run), run: run)
            lines.append(String(format: "%@: literal %+7.1f ms, default %+6.1f ms",
                                preset.name.padding(toLength: 11, withPad: " ", startingAt: 0), literal.meanMs, refined.meanMs))
            XCTAssertLessThan(literal.meanMs, -60, preset.name)
            XCTAssertGreaterThan(literal.meanMs, -130, preset.name)
            XCTAssertLessThan(abs(refined.meanMs), 36, preset.name)
            // Even the literal rule honours "after ≥ 80 ms of stance".
            let literalAnalysis = SyntheticClips.analyze(run, configuration: literalRule)
            for step in literalAnalysis.steps {
                if let contactTime = step.contactTime { XCTAssertGreaterThanOrEqual(contactTime, 0.080 - 1e-9) }
            }
        }
        print(lines.joined(separator: "\n"))
    }

    /// The toe-off threshold is configurable and matters: in FootPose mode a higher threshold is crossed later.
    func testToeOffThresholdIsConfigurable() throws {
        let run = try SyntheticClips.treadmill(fps: 240, footKeypoints: true)
        var high = GaitConfiguration()
        high.toeOffVerticalSpeedLegLengthsPerSecond = 0.8
        let reference = EventComparison.compare(.toeOff, analysis: SyntheticClips.analyze(run), run: run)
        let later = EventComparison.compare(.toeOff, analysis: SyntheticClips.analyze(run, configuration: high), run: run)
        XCTAssertGreaterThan(later.meanMs, reference.meanMs + 2)
    }

    // MARK: Step counts

    /// Every contact that is fully in view is found, nothing is invented, on every clean clip of the grid.
    func testStepCountsOnCleanClips() throws {
        for footKeypoints in [false, true] {
            for cell in try AccuracyGrid.cells(footKeypoints: footKeypoints) where !cell.isNoisy {
                let label = "\(footKeypoints ? "FootPose" : "ankle") \(cell.preset) \(cell.environment.rawValue) \(cell.fps) fps"
                XCTAssertEqual(cell.contact.missedExpected, 0, "\(label): missed contacts")
                XCTAssertEqual(cell.toeOff.missedExpected, 0, "\(label): missed toe-offs")
                XCTAssertEqual(cell.contact.unmatchedDetections, 0, "\(label): invented contacts")
                XCTAssertEqual(cell.toeOff.unmatchedDetections, 0, "\(label): invented toe-offs")
                XCTAssertGreaterThanOrEqual(cell.stepCount, cell.contact.expected, label)
                XCTAssertLessThanOrEqual(cell.stepCount, cell.truthContactCount, label)
                XCTAssertGreaterThanOrEqual(cell.contact.expected, cell.environment == .treadmill ? 14 : 8, "\(label): the clip holds enough contacts")
                // Valid steps: treadmill loses at most the stance cut off by the end of the clip; outdoors the
                // contacts outside the central 70 % of the frame go too.
                if cell.environment == .treadmill {
                    XCTAssertGreaterThanOrEqual(cell.validStepCount, cell.stepCount - 1, label)
                } else {
                    XCTAssertGreaterThanOrEqual(cell.validStepCount, 8, label)
                }
            }
        }
    }

    /// With detector noise and dropouts: at most 10 % of the expected contacts missed, at most 5 % invented.
    func testStepCountsOnNoisyClips() throws {
        for footKeypoints in [false, true] {
            for cell in try AccuracyGrid.cells(footKeypoints: footKeypoints) where cell.isNoisy {
                let label = "\(footKeypoints ? "FootPose" : "ankle") noisy \(cell.environment.rawValue) \(cell.fps) fps"
                XCTAssertLessThanOrEqual(Double(cell.contact.missedExpected), 0.10 * Double(cell.contact.expected), "\(label): missed contacts")
                XCTAssertLessThanOrEqual(Double(cell.contact.unmatchedDetections), 0.05 * Double(cell.contact.expected), "\(label): invented contacts")
                XCTAssertLessThanOrEqual(Double(cell.toeOff.unmatchedDetections), 0.05 * Double(cell.contact.expected), "\(label): invented toe-offs")
                XCTAssertGreaterThan(cell.validStepCount, 0, label)
            }
        }
    }

    /// The committed demo clips (what the simulator plays) analyse to their true passes and a usable number of steps.
    func testCommittedDemoClips() throws {
        for fixture in SyntheticFixtures.all {
            let clip = try SyntheticFixtures.load(fixture)
            let capture = try XCTUnwrap(clip.capture, fixture.name)
            let profile = try XCTUnwrap(clip.profile, fixture.name)
            let truth = try XCTUnwrap(clip.truth, fixture.name)
            let analysis = GaitAnalyzer().analyze(GaitInput(track: clip.track, capture: capture, profile: profile))
            XCTAssertEqual(analysis.passes, truth.passes, fixture.name)
            XCTAssertFalse(analysis.usedFootKeypoints, "the demo clips carry Vision joints only")
            XCTAssertGreaterThanOrEqual(analysis.validSteps.count, 5, fixture.name)
            XCTAssertEqual(try XCTUnwrap(analysis.scale).metersPerPixel, truth.metersPerPixel, accuracy: 0.015 * truth.metersPerPixel, fixture.name)
            for step in analysis.steps {
                let nearest = truth.events.filter { $0.kind == .initialContact && $0.side == step.side }
                    .map { abs($0.time - step.initialContact.time) }.min()
                XCTAssertLessThan(try XCTUnwrap(nearest), 0.035, "\(fixture.name): contact \(step.index)")
            }
        }
    }

    /// The demo fixtures' configurations (ankle-only, mild noise), regenerated: every expected contact is found.
    func testDemoFixtureConfigurations() throws {
        for fixture in SyntheticFixtures.all {
            let run = try SyntheticClips.run(fixture.config)
            let analysis = SyntheticClips.analyze(run)
            XCTAssertEqual(analysis.passes, run.truth.passes, fixture.name)
            XCTAssertFalse(analysis.usedFootKeypoints)
            let contacts = EventComparison.compare(.initialContact, analysis: analysis, run: run)
            XCTAssertEqual(contacts.missedExpected, 0, fixture.name)
            XCTAssertEqual(contacts.unmatchedDetections, 0, fixture.name)
            XCTAssertLessThan(contacts.worstMs, 35, fixture.name)
            XCTAssertGreaterThanOrEqual(analysis.validSteps.count, 5, fixture.name)
        }
    }
}
