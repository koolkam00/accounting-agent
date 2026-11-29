import Core
import TestSupport
import XCTest
@testable import GaitKit

final class GaitAnalyzerTests: XCTestCase {
    private let emptyTrack = PoseTrack(frames: [], nominalFPS: 120, imageSize: PixelSize(width: 1920, height: 1080),
                                       hasFootKeypoints: false, source: .fixture)

    // MARK: Never refuses

    /// "GaitKit never refuses; it returns what it found (possibly zero steps)."
    func testEmptyTrackGivesAnEmptyAnalysis() {
        for environment in CaptureEnvironment.allCases {
            let analysis = GaitAnalyzer().analyze(GaitInput(track: emptyTrack, capture: Samples.captureMetadata(environment: environment),
                                                            profile: Samples.runnerProfile()))
            XCTAssertTrue(analysis.events.isEmpty)
            XCTAssertTrue(analysis.steps.isEmpty)
            XCTAssertTrue(analysis.passes.isEmpty)
            XCTAssertNil(analysis.legLengthPixels)
            XCTAssertTrue(analysis.rejectedFrameIndices.isEmpty)
            XCTAssertFalse(analysis.usedFootKeypoints)
        }
    }

    func testAStandingPersonGivesZeroSteps() throws {
        let run = try SyntheticClips.treadmill()
        // The standing calibration frames: nobody is running.
        let track = PoseTrack(frames: run.standingFrames, nominalFPS: run.track.nominalFPS, imageSize: run.track.imageSize,
                              hasFootKeypoints: false, source: .synthetic)
        for environment in CaptureEnvironment.allCases {
            var capture = run.capture
            capture.environment = environment
            capture.treadmillBeltSpeedMetersPerSecond = environment == .treadmill ? 3.3 : nil
            let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: capture, profile: run.profile))
            XCTAssertTrue(analysis.steps.isEmpty, environment.rawValue)
            XCTAssertTrue(analysis.events.isEmpty)
        }
    }

    func testDegenerateInputsDoNotCrash() throws {
        let run = try SyntheticClips.treadmill(fps: 60, seconds: 2)
        let analyzer = GaitAnalyzer()
        // A single frame; two frames with the same timestamp; frames with no joints; unusable gravity; zero-size image.
        var single = run.track
        single.frames = Array(single.frames.prefix(1))
        XCTAssertTrue(analyzer.analyze(GaitInput(track: single, capture: run.capture, profile: run.profile)).steps.isEmpty)
        var frozen = run.track
        for index in frozen.frames.indices { frozen.frames[index].timestamp = 1 }
        XCTAssertTrue(analyzer.analyze(GaitInput(track: frozen, capture: run.capture, profile: run.profile)).steps.isEmpty)
        var hollow = run.track
        for index in hollow.frames.indices { hollow.frames[index].joints = [:] }
        let hollowAnalysis = analyzer.analyze(GaitInput(track: hollow, capture: run.capture, profile: run.profile))
        XCTAssertTrue(hollowAnalysis.steps.isEmpty)
        XCTAssertNil(hollowAnalysis.legLengthPixels)
        var capture = run.capture
        capture.gravityDown = Vector2(x: .nan, y: .nan)
        XCTAssertFalse(analyzer.analyze(GaitInput(track: run.track, capture: capture, profile: run.profile)).steps.isEmpty,
                       "unusable gravity falls back to the image axes")
        var tiny = run.track
        tiny.imageSize = PixelSize(width: 0, height: 0)
        _ = analyzer.analyze(GaitInput(track: tiny, capture: run.capture, profile: run.profile))
        var nonFinite = run.track
        nonFinite.frames[5].joints[.rightAnkle] = Keypoint(x: .nan, y: .infinity, confidence: 0.9)
        XCTAssertFalse(analyzer.analyze(GaitInput(track: nonFinite, capture: run.capture, profile: run.profile)).steps.isEmpty)
        var outdoorCapture = run.capture
        outdoorCapture.environment = .outdoor
        // A treadmill clip labelled outdoor: the hips do not travel, so nothing counts as running.
        XCTAssertTrue(analyzer.analyze(GaitInput(track: run.track, capture: outdoorCapture, profile: run.profile)).steps.isEmpty)
    }

    // MARK: Structure of the result

    func testEventsAreSortedAndEveryStepOwnsItsEvents() throws {
        for run in [try SyntheticClips.treadmill(), try SyntheticClips.outdoor()] {
            let analysis = SyntheticClips.analyze(run)
            XCTAssertEqual(analysis.events.map(\.time), analysis.events.map(\.time).sorted())
            XCTAssertEqual(analysis.steps.map(\.index), Array(analysis.steps.indices))
            XCTAssertEqual(analysis.steps.map(\.initialContact.time), analysis.steps.map(\.initialContact.time).sorted())
            XCTAssertEqual(analysis.initialContacts.count, analysis.steps.count)
            XCTAssertEqual(analysis.events.filter { $0.kind == .toeOff }.count, analysis.steps.filter { $0.toeOff != nil }.count)
            for step in analysis.steps {
                XCTAssertEqual(step.initialContact.kind, .initialContact)
                XCTAssertEqual(step.initialContact.side, step.side)
                XCTAssertTrue(analysis.events.contains(step.initialContact))
                if let toeOff = step.toeOff {
                    XCTAssertEqual(toeOff.kind, .toeOff)
                    XCTAssertEqual(toeOff.side, step.side)
                    XCTAssertTrue(analysis.events.contains(toeOff))
                    // §4.6.3 "after ≥ 80 ms of stance".
                    XCTAssertGreaterThanOrEqual(toeOff.time - step.initialContact.time, 0.080 - 1e-9)
                }
                XCTAssertEqual(step.nextContralateralContact?.side, step.nextContralateralContact == nil ? nil : step.side.opposite)
                XCTAssertEqual(step.nextIpsilateralContact?.side, step.nextIpsilateralContact == nil ? nil : step.side)
            }
        }
    }

    /// "Steps and events never span passes."
    func testStepsAndEventsNeverSpanPasses() throws {
        let run = try SyntheticClips.outdoor()
        let analysis = SyntheticClips.analyze(run)
        XCTAssertEqual(Set(analysis.steps.map(\.passIndex)), [0, 1])
        for step in analysis.steps {
            let pass = try XCTUnwrap(analysis.pass(for: step))
            XCTAssertEqual(step.isNearSide, step.side == pass.nearSide)
            let linked = [step.initialContact, step.toeOff, step.nextContralateralContact, step.nextIpsilateralContact].compactMap { $0 }
            for event in linked {
                XCTAssertTrue(pass.contains(frameIndex: event.frameIndex), "step \(step.index): an event lies outside pass \(pass.index)")
            }
        }
        // The last contact of the first pass is not closed by the first contact of the second.
        let lastOfFirstPass = try XCTUnwrap(analysis.steps.last { $0.passIndex == 0 })
        XCTAssertNil(lastOfFirstPass.nextContralateralContact)
        // Out-and-back: near-side steps of both body sides (the contract's "mixes left-near and right-near steps").
        XCTAssertEqual(Set(analysis.validNearSideSteps.map(\.side)), [.left, .right])
    }

    func testFrameIndexIsTheNearestFrameAndTimesAreSubFrame() throws {
        let run = try SyntheticClips.treadmill(fps: 60)
        let analysis = SyntheticClips.analyze(run)
        var offGrid = 0
        for event in analysis.events {
            let frame = run.track.frames[event.frameIndex]
            XCTAssertLessThanOrEqual(abs(frame.timestamp - event.time), 0.5 / 60 + 1e-9)
            if abs(frame.timestamp - event.time) > 1e-4 { offGrid += 1 }
        }
        XCTAssertGreaterThan(offGrid, analysis.events.count / 2, "event times are interpolated between frames, not snapped to them")
    }

    func testAlternatingFeetAndLinkedContacts() throws {
        let run = try SyntheticClips.treadmill(seconds: 5)
        let steps = SyntheticClips.analyze(run).steps
        for (step, next) in zip(steps, steps.dropFirst()) {
            XCTAssertEqual(next.side, step.side.opposite)
            XCTAssertEqual(step.nextContralateralContact, next.initialContact)
        }
        for (step, afterNext) in zip(steps, steps.dropFirst(2)) {
            XCTAssertEqual(step.nextIpsilateralContact, afterNext.initialContact)
        }
        let stepTimes = steps.compactMap(\.stepTime)
        let truthStepTime = 60 / run.config.cadenceSPM
        for stepTime in stepTimes { XCTAssertEqual(stepTime, truthStepTime, accuracy: 0.004) }
    }

    // MARK: Foot keypoints

    func testUsedFootKeypointsFollowsTheTrackAndTheFlag() throws {
        let withFeet = try SyntheticClips.treadmill(footKeypoints: true)
        XCTAssertTrue(SyntheticClips.analyze(withFeet).usedFootKeypoints)
        // Flag `footPose` off: the ankle fallback, even though the keypoints are there.
        let flagOff = SyntheticClips.analyze(withFeet, flags: FeatureFlags(overrides: [.footPose: false]))
        XCTAssertFalse(flagOff.usedFootKeypoints)
        // No foot keypoints in the track (the MVP: there is no FootPose model).
        let withoutFeet = try SyntheticClips.treadmill(footKeypoints: false)
        XCTAssertFalse(SyntheticClips.analyze(withoutFeet).usedFootKeypoints)
        // The ankle fallback on the same motion gives the same events whether the keypoints were absent or switched off.
        let stripped = GaitAnalyzer().analyze(GaitInput(track: withFeet.track.strippingFootKeypoints(), capture: withFeet.capture, profile: withFeet.profile))
        XCTAssertEqual(stripped.events, flagOff.events)
        XCTAssertEqual(flagOff.events.count, SyntheticClips.analyze(withoutFeet).events.count)
    }

    func testATrackThatClaimsFootKeypointsButHasNoneFallsBackToTheAnkle() throws {
        let run = try SyntheticClips.treadmill(footKeypoints: false)
        var track = run.track
        track.hasFootKeypoints = true
        let analysis = GaitAnalyzer().analyze(GaitInput(track: track, capture: run.capture, profile: run.profile))
        XCTAssertFalse(analysis.usedFootKeypoints)
        XCTAssertEqual(analysis.events, SyntheticClips.analyze(run).events)
    }

    func testAnalysisIsDeterministic() throws {
        let run = try SyntheticClips.run(SyntheticClips.config(.noisy, fps: 120, environment: .outdoor, footKeypoints: true))
        XCTAssertEqual(SyntheticClips.analyze(run), SyntheticClips.analyze(run))
    }

    func testAnalysisRoundTripsThroughCodable() throws {
        let analysis = SyntheticClips.analyze(try SyntheticClips.outdoor(fps: 60))
        let decoded = try JSONDecoder().decode(GaitAnalysis.self, from: JSONEncoder().encode(analysis))
        XCTAssertEqual(decoded, analysis)
    }

    func testInjectedScaleEstimatorIsUsed() throws {
        struct Fixed: ReferenceObjectScaleSource {
            func estimate(_ context: ScaleContext) -> ScaleEstimate? {
                ScaleEstimate(metersPerPixel: 0.0123, method: .referenceObject, relativeUncertainty: 0.01)
            }
        }
        let run = try SyntheticClips.treadmill()
        let analyzer = GaitAnalyzer(configuration: GaitConfiguration(), scaleEstimator: ScaleEstimator(referenceObject: Fixed()))
        XCTAssertEqual(analyzer.analyze(SyntheticClips.input(run)).scale?.method, .standingHeight, "flag off: the injected source is ignored")
        let on = analyzer.analyze(SyntheticClips.input(run, flags: FeatureFlags(overrides: [.referenceObjectScale: true])))
        XCTAssertEqual(on.scale?.metersPerPixel, 0.0123)
    }
}
