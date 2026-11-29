import Core
import XCTest
@testable import CaptureKit

/// Task rule: "`CaptureReadiness` = all blocking checks pass, held for a debounce period."
final class ReadinessTests: XCTestCase {
    private let evaluator = LiveCheckEvaluator()
    private var passing: [LiveCheckResult] { evaluator.evaluate(.ideal()) }

    private func results(_ change: (inout LiveCheckInput) -> Void) -> [LiveCheckResult] {
        var input = LiveCheckInput.ideal()
        change(&input)
        return evaluator.evaluate(input)
    }

    func testDefaultHoldIsThreeQuartersOfASecond() {
        XCTAssertEqual(ReadinessDebouncer.defaultHoldSeconds, 0.75)
        XCTAssertEqual(ReadinessDebouncer().holdSeconds, 0.75)
        XCTAssertEqual(ReadinessDebouncer(holdSeconds: -3).holdSeconds, 0)
        XCTAssertEqual(ReadinessDebouncer(holdSeconds: .nan).holdSeconds, 0.75)
    }

    func testReadyOnlyAfterTheChecksHaveHeldForTheWholePeriod() {
        var debouncer = ReadinessDebouncer(holdSeconds: 0.75)
        let first = debouncer.update(results: passing, at: 10)
        XCTAssertTrue(first.isPassingNow)
        XCTAssertFalse(first.isReady, "one good evaluation is not enough")
        XCTAssertEqual(first.heldSeconds, 0)
        XCTAssertFalse(debouncer.update(results: passing, at: 10.74).isReady)
        let held = debouncer.update(results: passing, at: 10.75)
        XCTAssertTrue(held.isReady)
        XCTAssertEqual(held.heldSeconds, 0.75, accuracy: 1e-12)
        XCTAssertTrue(debouncer.update(results: passing, at: 30).isReady)
    }

    func testAFailingBlockingCheckLosesReadinessAtOnceAndTheHoldStartsAgain() {
        var debouncer = ReadinessDebouncer(holdSeconds: 0.5)
        _ = debouncer.update(results: passing, at: 0)
        XCTAssertTrue(debouncer.update(results: passing, at: 0.5).isReady)
        let lost = debouncer.update(results: results { $0.pose = nil; $0.peopleCount = 0 }, at: 0.6)
        XCTAssertFalse(lost.isReady)
        XCTAssertFalse(lost.isPassingNow)
        XCTAssertEqual(lost.blockingCheckIDs, [.runnerVisible, .runnerInFrame, .runnerSize, .cameraAngle])
        XCTAssertEqual(lost.heldSeconds, 0)
        XCTAssertFalse(debouncer.update(results: passing, at: 0.7).isReady, "the hold starts from scratch")
        XCTAssertFalse(debouncer.update(results: passing, at: 1.1).isReady)
        XCTAssertTrue(debouncer.update(results: passing, at: 1.2).isReady)
    }

    /// A warning is usable: 60 fps, a slightly leaning phone and a serious (not critical) temperature do not block.
    func testWarningsDoNotBlock() {
        let warned = results {
            $0.selectedFrameRate = 60
            $0.motion = .held(rollDegrees: 5, tiltDegrees: 0, steadiness: 0.8)
            $0.thermalState = .serious
            $0.freeDiskBytes = 1_000_000_000
        }
        XCTAssertEqual(warned.filter { $0.state == .warn }.map(\.id), [.storage, .thermalState, .frameRate, .phoneSteady, .phoneLevel])
        let readiness = CaptureReadiness(results: warned)
        XCTAssertTrue(readiness.isPassingNow)
        XCTAssertEqual(readiness.blockingCheckIDs, [])
        XCTAssertEqual(readiness.passedCheckCount, readiness.totalCheckCount - 5)
    }

    func testAdvisoryFailuresDoNotBlock() {
        let advisory = results {
            $0.exposureDurationSeconds = 1.0 / 30
            $0.peopleCount = 3
            $0.pose = TestFigure.standing(bodyHeight: 594, hip: Vector2(x: 960, y: 540 + 0.4 * 594 - 0.2 * 594))
        }
        XCTAssertEqual(advisory[.shutterSpeed]?.state, .fail)
        XCTAssertEqual(advisory[.singlePerson]?.state, .warn)
        XCTAssertEqual(advisory[.lensHeight]?.state, .warn)
        XCTAssertTrue(CaptureReadiness(results: advisory).isPassingNow)
    }

    /// "All blocking checks pass": a blocking check that cannot be judged has not passed.
    func testAnUnknownBlockingCheckBlocks() {
        let noMotion = results { $0.motion = nil }
        XCTAssertEqual(noMotion[.phoneLevel]?.state, .unknown)
        let readiness = CaptureReadiness(results: noMotion)
        XCTAssertFalse(readiness.isPassingNow)
        XCTAssertEqual(readiness.blockingCheckIDs, [.phoneSteady, .phoneLevel])
        XCTAssertFalse(readiness.isDeviceReady)
    }

    /// While armed outdoors the runner walks out of the picture; only setup and device checks may disarm.
    func testDeviceReadinessIgnoresTheRunner() {
        let gone = CaptureReadiness(results: results { $0.pose = nil; $0.peopleCount = 0 })
        XCTAssertFalse(gone.isPassingNow)
        XCTAssertTrue(gone.isDeviceReady)
        let knocked = CaptureReadiness(results: results { $0.motion = .held(rollDegrees: 30) })
        XCTAssertFalse(knocked.isDeviceReady)
        let noHeight = CaptureReadiness(results: results { $0.runnerHeightCm = nil })
        XCTAssertFalse(noHeight.isDeviceReady, "setup checks count as device readiness")
    }

    func testNoResultsAreNeverReady() {
        var debouncer = ReadinessDebouncer(holdSeconds: 0)
        XCTAssertFalse(debouncer.update(results: [], at: 5).isReady)
        XCTAssertEqual(CaptureReadiness(results: []).isDeviceReady, false)
        XCTAssertEqual(CaptureReadiness.notReady.isReady, false)
    }

    func testAZeroHoldIsReadyImmediatelyAndResetForgets() {
        var instant = ReadinessDebouncer(holdSeconds: 0)
        XCTAssertTrue(instant.update(results: passing, at: 1).isReady)
        var debouncer = ReadinessDebouncer(holdSeconds: 1)
        _ = debouncer.update(results: passing, at: 0)
        debouncer.reset()
        XCTAssertFalse(debouncer.update(results: passing, at: 1).isReady)
        XCTAssertTrue(debouncer.update(results: passing, at: 2).isReady)
    }

    func testTimeRunningBackwardsRestartsTheHold() {
        var debouncer = ReadinessDebouncer(holdSeconds: 1)
        _ = debouncer.update(results: passing, at: 10)
        let earlier = debouncer.update(results: passing, at: 4)
        XCTAssertFalse(earlier.isReady)
        XCTAssertEqual(earlier.heldSeconds, 0)
        XCTAssertTrue(debouncer.update(results: passing, at: 5).isReady)
    }
}
