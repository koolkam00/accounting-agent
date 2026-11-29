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

    func testDefaults() {
        XCTAssertEqual(ReadinessDebouncer.defaultHoldSeconds, 0.75)
        XCTAssertEqual(ReadinessDebouncer.defaultGraceSeconds, 0.25)
        XCTAssertEqual(ReadinessDebouncer().holdSeconds, 0.75)
        XCTAssertEqual(ReadinessDebouncer().graceSeconds, 0.25)
        XCTAssertEqual(ReadinessDebouncer(holdSeconds: -3, graceSeconds: -1).holdSeconds, 0)
        XCTAssertEqual(ReadinessDebouncer(holdSeconds: -3, graceSeconds: -1).graceSeconds, 0)
        XCTAssertEqual(ReadinessDebouncer(holdSeconds: .nan, graceSeconds: .nan).holdSeconds, 0.75)
        XCTAssertEqual(ReadinessDebouncer(holdSeconds: .nan, graceSeconds: .nan).graceSeconds, 0.25)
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

    /// With no grace, readiness is lost on the first failing evaluation and the hold starts from scratch.
    func testAFailingBlockingCheckLosesReadinessAndTheHoldStartsAgain() {
        var debouncer = ReadinessDebouncer(holdSeconds: 0.5, graceSeconds: 0)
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

    /// A detector blip (a joint missing for a frame or three) must not send the runner back to the start:
    /// a failure only counts once it has lasted 0.25 s.
    func testABlipShorterThanTheGraceIsForgivenButReportedHonestly() {
        var debouncer = ReadinessDebouncer(holdSeconds: 0.5, graceSeconds: 0.25)
        let failing = results { $0.pose = nil; $0.peopleCount = 0 }
        let step = 1.0 / 15
        _ = debouncer.update(results: passing, at: 0)
        XCTAssertTrue(debouncer.update(results: passing, at: 8 * step).isReady)
        for look in 9...11 {
            let blip = debouncer.update(results: failing, at: Double(look) * step)
            XCTAssertTrue(blip.isReady, "look \(look): still within the grace")
            XCTAssertFalse(blip.isPassingNow, "the latest evaluation is reported as it is")
            XCTAssertEqual(blip.blockingCheckIDs.first, .runnerVisible)
        }
        let back = debouncer.update(results: passing, at: 12 * step)
        XCTAssertTrue(back.isReady)
        XCTAssertEqual(back.heldSeconds, 12 * step, accuracy: 1e-12, "the hold was never broken")
        // A failure that lasts: four looks in a row is 0.267 s after the last good one.
        for look in 13...15 { XCTAssertTrue(debouncer.update(results: failing, at: Double(look) * step).isReady) }
        let lost = debouncer.update(results: failing, at: 16 * step)
        XCTAssertFalse(lost.isReady)
        XCTAssertEqual(lost.heldSeconds, 0)
        XCTAssertFalse(debouncer.update(results: passing, at: 17 * step).isReady, "and now the hold starts again")
    }

    func testABlipWhileStillHoldingDoesNotRestartTheHoldButAFailureFromTheStartIsNotForgiven() {
        var debouncer = ReadinessDebouncer(holdSeconds: 0.75, graceSeconds: 0.25)
        let failing = results { $0.pose = nil; $0.peopleCount = 0 }
        XCTAssertFalse(debouncer.update(results: failing, at: 0).isReady, "never passed: nothing to forgive")
        XCTAssertTrue(debouncer.update(results: failing, at: 0.1).isDeviceReady, "the phone itself is fine")
        _ = debouncer.update(results: passing, at: 1.0)
        _ = debouncer.update(results: failing, at: 1.1)
        let held = debouncer.update(results: passing, at: 1.75)
        XCTAssertTrue(held.isReady, "0.75 s after the first pass, despite the blip")
    }

    /// The same grace steadies device readiness, which is what keeps a capture armed.
    func testDeviceReadinessIsSteadiedToo() {
        var debouncer = ReadinessDebouncer(holdSeconds: 0, graceSeconds: 0.25)
        let knocked = results { $0.motion = .held(rollDegrees: 30) }
        XCTAssertFalse(debouncer.update(results: knocked, at: 0).isDeviceReady, "never level: not forgiven")
        XCTAssertTrue(debouncer.update(results: passing, at: 1).isDeviceReady)
        XCTAssertTrue(debouncer.update(results: knocked, at: 1.1).isDeviceReady, "a bump")
        XCTAssertTrue(debouncer.update(results: knocked, at: 1.2).isDeviceReady)
        XCTAssertFalse(debouncer.update(results: knocked, at: 1.25).isDeviceReady, "knocked over")
        XCTAssertFalse(CaptureReadiness(results: knocked).isDeviceReady, "without the debouncer there is no grace")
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
        debouncer.reset()
        XCTAssertFalse(debouncer.update(results: results { $0.pose = nil; $0.peopleCount = 0 }, at: 2.1).isReady, "reset forgets the grace too")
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
