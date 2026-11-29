import Core
import TestSupport
import XCTest
@testable import GaitKit

/// Spec §4.6.2: "On a treadmill, subtract the belt velocity, so the foot is ~stationary relative to the belt."
final class BeltSpeedTests: XCTestCase {
    private func plantedVelocity(_ run: SyntheticRun) throws -> Double {
        let frames = run.track.frames
        let span = 0...(frames.count - 1)
        let timeline = try XCTUnwrap(PassTimeline(frames: frames[span], nominalFPS: run.track.nominalFPS))
        let sampler = JointSampler(frames: frames, span: span, rejected: [], minimumConfidence: 0.05)
        return try XCTUnwrap(PlantedFootObserver(configuration: GaitConfiguration())
            .plantedVelocity(sampler: sampler, axes: GravityAxes(gravityDown: run.capture.gravityDown), timeline: timeline))
    }

    /// "estimated robustly from the feet themselves while they are at their lowest": within 3 % of the true belt
    /// speed in pixels per second on clean clips, 5 % with detector noise, for every preset and both facings.
    func testPlantedFeetGiveTheBeltVelocityInPixelsPerSecond() throws {
        for fps in SyntheticClips.frameRates {
            for preset in SyntheticClips.presets {
                for nearSide in BodySide.allCases {
                    var config = SyntheticClips.config(preset.config, fps: fps, environment: .treadmill, footKeypoints: false)
                    config.treadmillNearSide = nearSide
                    let run = try SyntheticClips.run(config)
                    let truth = config.speedMetersPerSecond / run.truth.metersPerPixel * cos(config.cameraYawDegrees * Double.pi / 180)
                    let observed = try plantedVelocity(run)
                    // Facing image-right (right side near), planted feet travel towards image-left: negative.
                    XCTAssertEqual(observed < 0, nearSide == .right, "\(preset.name) \(fps)")
                    XCTAssertEqual(abs(observed), truth, accuracy: (preset.isNoisy ? 0.05 : 0.03) * truth, "\(preset.name) \(fps) \(nearSide.rawValue)")
                }
            }
        }
    }

    func testResolverPrefersTheEnteredSpeedThroughTheScale() {
        let resolver = BeltSpeedResolver(disagreementTolerance: 0.2)
        let scale = ScaleEstimate(metersPerPixel: 0.003, method: .standingHeight, relativeUncertainty: 0.03)
        // 3.3 m/s at 3 mm per pixel = 1100 px/s; the feet say 1080 px/s (within 20 %): the entered speed is used.
        XCTAssertEqual(resolver.pixelsPerSecond(entered: 3.3, scale: scale, observed: -1080) ?? 0, 1100, accuracy: 1e-9)
        // Nothing observed: still the entered speed.
        XCTAssertEqual(resolver.pixelsPerSecond(entered: 3.3, scale: scale, observed: nil) ?? 0, 1100, accuracy: 1e-9)
    }

    func testResolverFallsBackOnTheFeetWithoutAnEnteredSpeedOrWithoutAScale() {
        let resolver = BeltSpeedResolver(disagreementTolerance: 0.2)
        let scale = ScaleEstimate(metersPerPixel: 0.003, method: .standingHeight, relativeUncertainty: 0.03)
        XCTAssertEqual(resolver.pixelsPerSecond(entered: nil, scale: scale, observed: -1080), 1080)
        XCTAssertEqual(resolver.pixelsPerSecond(entered: 3.3, scale: nil, observed: 1080), 1080)
        XCTAssertEqual(resolver.pixelsPerSecond(entered: 0, scale: scale, observed: -1080), 1080)
        XCTAssertNil(resolver.pixelsPerSecond(entered: nil, scale: nil, observed: nil))
        XCTAssertNil(resolver.pixelsPerSecond(entered: nil, scale: scale, observed: 0))
        XCTAssertNil(resolver.pixelsPerSecond(entered: nil, scale: scale, observed: .nan))
    }

    func testResolverLetsTheFeetOverruleAnEnteredSpeedThatDisagrees() {
        let resolver = BeltSpeedResolver(disagreementTolerance: 0.2)
        let scale = ScaleEstimate(metersPerPixel: 0.003, method: .standingHeight, relativeUncertainty: 0.03)
        // Entered 12 (km/h typed into a m/s field): 4000 px/s against 1100 px/s on the feet.
        XCTAssertEqual(resolver.pixelsPerSecond(entered: 12, scale: scale, observed: -1100), 1100)
        // Just inside and just outside the tolerance.
        XCTAssertEqual(resolver.pixelsPerSecond(entered: 3.3, scale: scale, observed: 1100 / 1.19) ?? 0, 1100, accuracy: 1e-9)
        XCTAssertEqual(resolver.pixelsPerSecond(entered: 3.3, scale: scale, observed: 1100 / 1.21) ?? 0, 1100 / 1.21, accuracy: 1e-9)
    }

    /// End to end: without an entered speed the events are the same as with it (to within 3 ms).
    func testEventsDoNotDependOnWhereTheBeltSpeedCameFrom() throws {
        let run = try SyntheticClips.treadmill(fps: 240)
        let reference = SyntheticClips.analyze(run)
        var capture = run.capture
        capture.treadmillBeltSpeedMetersPerSecond = nil
        let estimated = GaitAnalyzer().analyze(GaitInput(track: run.track, capture: capture, profile: run.profile))
        capture.treadmillBeltSpeedMetersPerSecond = 9.9          // a wrong entry: the feet overrule it for detection
        let wrong = GaitAnalyzer().analyze(GaitInput(track: run.track, capture: capture, profile: run.profile))
        XCTAssertEqual(wrong.speedMetersPerSecond, 9.9, "the reported speed is still what the runner entered")
        for other in [estimated, wrong] {
            XCTAssertEqual(other.events.count, reference.events.count)
            for (event, expected) in zip(other.events, reference.events) {
                XCTAssertEqual(event.kind, expected.kind)
                XCTAssertEqual(event.side, expected.side)
                XCTAssertEqual(event.time, expected.time, accuracy: 0.003)
            }
        }
        XCTAssertEqual(wrong.events, estimated.events, "both runs used the belt speed read off the feet")
    }

    /// No scale at all (no height): the treadmill events still come out, from the feet-based belt speed.
    func testTreadmillEventsWithoutAnyScale() throws {
        let run = try SyntheticClips.treadmill(fps: 120)
        let analysis = GaitAnalyzer().analyze(GaitInput(track: run.track, capture: run.capture, profile: RunnerProfile()))
        XCTAssertNil(analysis.scale)
        XCTAssertEqual(analysis.speedMetersPerSecond, run.config.speedMetersPerSecond, "the entered speed needs no scale")
        XCTAssertEqual(analysis.steps.count, SyntheticClips.analyze(run).steps.count)
    }
}
