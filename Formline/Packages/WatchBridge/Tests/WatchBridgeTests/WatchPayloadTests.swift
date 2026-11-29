import Core
import Foundation
import WatchBridge
import XCTest

/// The values inside messages: what they keep, what they repair, and how they tie to Core.
final class WatchPayloadTests: XCTestCase {
    // MARK: LiveFormSample

    func testALiveFormSampleKeepsEachValueOrItsAbsence() {
        let full = LiveFormSample(cadenceStepsPerMinute: 172, groundContactTimeMilliseconds: 238.5, verticalOscillationCentimeters: 8.4)
        XCTAssertEqual(full.cadenceStepsPerMinute, 172)
        XCTAssertEqual(full.groundContactTimeMilliseconds, 238.5)
        XCTAssertEqual(full.verticalOscillationCentimeters, 8.4)
        XCTAssertFalse(full.isEmpty)

        let cadenceOnly = LiveFormSample(cadenceStepsPerMinute: 168)
        XCTAssertEqual(cadenceOnly.cadenceStepsPerMinute, 168)
        XCTAssertNil(cadenceOnly.groundContactTimeMilliseconds)
        XCTAssertNil(cadenceOnly.verticalOscillationCentimeters)
        XCTAssertFalse(cadenceOnly.isEmpty)

        XCTAssertTrue(LiveFormSample.empty.isEmpty)
        XCTAssertTrue(LiveFormSample().isEmpty)
        XCTAssertEqual(LiveFormSample.empty, LiveFormSample())
    }

    /// Contract B3: cadence in spm, times in ms, lengths in cm. The sample's fields are named after the units
    /// of Core's W1, W2 and W3, and `value(for:)` hands each one out under its Core identifier.
    func testALiveFormSampleUsesCoresWatchMetricsAndTheirCanonicalUnits() {
        XCTAssertEqual(LiveFormSample.metrics, [.watchCadence, .watchGroundContactTime, .watchVerticalOscillation])
        XCTAssertEqual(LiveFormSample.metrics.map(\.rawValue), ["W1", "W2", "W3"])
        XCTAssertEqual(MetricID.watchCadence.unit, .stepsPerMinute)
        XCTAssertEqual(MetricID.watchGroundContactTime.unit, .milliseconds)
        XCTAssertEqual(MetricID.watchVerticalOscillation.unit, .centimeters)

        let sample = LiveFormSample(cadenceStepsPerMinute: 172, groundContactTimeMilliseconds: 238.5, verticalOscillationCentimeters: 8.4)
        XCTAssertEqual(sample.value(for: .watchCadence), 172)
        XCTAssertEqual(sample.value(for: .watchGroundContactTime), 238.5)
        XCTAssertEqual(sample.value(for: .watchVerticalOscillation), 8.4)
        for metric in MetricID.allCases where !LiveFormSample.metrics.contains(metric) {
            XCTAssertNil(sample.value(for: metric), "\(metric.rawValue) is not carried by a live form sample")
        }
        for metric in LiveFormSample.metrics {
            XCTAssertNil(LiveFormSample.empty.value(for: metric))
        }
    }

    /// Honesty rule (contract A.12): hide rather than guess. A value that cannot be a measurement is dropped.
    func testValuesThatCannotBeMeasurementsAreDropped() {
        for bad in [Double.nan, .infinity, -.infinity, -1, -0.001, -Double.greatestFiniteMagnitude] {
            let sample = LiveFormSample(cadenceStepsPerMinute: bad, groundContactTimeMilliseconds: bad, verticalOscillationCentimeters: bad)
            XCTAssertTrue(sample.isEmpty, "\(bad)")
            XCTAssertEqual(sample, .empty)
        }
        let mixed = LiveFormSample(cadenceStepsPerMinute: 172, groundContactTimeMilliseconds: .nan, verticalOscillationCentimeters: -3)
        XCTAssertEqual(mixed, LiveFormSample(cadenceStepsPerMinute: 172))
    }

    func testZeroAndLargeValuesAreKept() {
        let standing = LiveFormSample(cadenceStepsPerMinute: 0, groundContactTimeMilliseconds: 0, verticalOscillationCentimeters: 0)
        XCTAssertEqual(standing.cadenceStepsPerMinute, 0)
        XCTAssertEqual(standing.groundContactTimeMilliseconds, 0)
        XCTAssertEqual(standing.verticalOscillationCentimeters, 0)
        XCTAssertFalse(standing.isEmpty)
        XCTAssertEqual(LiveFormSample(cadenceStepsPerMinute: 1e9).cadenceStepsPerMinute, 1e9, "this type does not judge plausibility")
    }

    func testTheSameRuleAppliesToASampleThatArrives() {
        let message = #"{"kind":"liveForm","sample":{"cadenceStepsPerMinute":-5,"groundContactTimeMilliseconds":240,"verticalOscillationCentimeters":null}}"#
        let expected = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt,
                                     message: .liveForm(LiveFormSample(groundContactTimeMilliseconds: 240)))
        XCTAssertDecoded(Outcomes.decoding(json: Fixtures.json(message: message)), expected)

        let dictionary = Fixtures.dictionary(message: ["kind": "liveForm", "sample": ["cadenceStepsPerMinute": 171, "verticalOscillationCentimeters": -2.5]])
        XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary),
                         WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .liveForm(LiveFormSample(cadenceStepsPerMinute: 171))))
    }

    // MARK: WatchReadinessSummary

    func testAReadinessSummaryKeepsConsistentValuesAsGiven() {
        let summary = WatchReadinessSummary(isReady: false, passedCheckCount: 4, totalCheckCount: 6, blockingCheckIDs: ["level", "distance"])
        XCTAssertFalse(summary.isReady)
        XCTAssertEqual(summary.passedCheckCount, 4)
        XCTAssertEqual(summary.totalCheckCount, 6)
        XCTAssertEqual(summary.failingCheckCount, 2)
        XCTAssertEqual(summary.blockingCheckIDs, ["level", "distance"], "most important first: the order is kept")

        // Ready although one check does not pass: that check is advice, not a gate.
        let ready = WatchReadinessSummary(isReady: true, passedCheckCount: 5, totalCheckCount: 6)
        XCTAssertTrue(ready.isReady)
        XCTAssertEqual(ready.failingCheckCount, 1)
        XCTAssertEqual(ready.blockingCheckIDs, [])
    }

    func testAReadinessSummaryRepairsCountsThatContradictEachOther() {
        let tooMany = WatchReadinessSummary(isReady: true, passedCheckCount: 9, totalCheckCount: 6)
        XCTAssertEqual(tooMany.passedCheckCount, 6)
        XCTAssertEqual(tooMany.totalCheckCount, 6)
        XCTAssertEqual(tooMany.failingCheckCount, 0)

        let negative = WatchReadinessSummary(isReady: false, passedCheckCount: -2, totalCheckCount: -6)
        XCTAssertEqual(negative.passedCheckCount, 0)
        XCTAssertEqual(negative.totalCheckCount, 0)
        XCTAssertEqual(negative, .noChecks)

        let extreme = WatchReadinessSummary(isReady: false, passedCheckCount: Int.max, totalCheckCount: Int.min)
        XCTAssertEqual(extreme.passedCheckCount, 0)
        XCTAssertEqual(extreme.totalCheckCount, 0)
        XCTAssertEqual(WatchReadinessSummary(isReady: false, passedCheckCount: Int.min, totalCheckCount: Int.max).failingCheckCount, Int.max)
    }

    /// A summary that names a check standing in the way is not ready, whatever the flag said.
    func testASummaryThatListsABlockingCheckIsNeverReady() {
        let summary = WatchReadinessSummary(isReady: true, passedCheckCount: 5, totalCheckCount: 6, blockingCheckIDs: ["level"])
        XCTAssertFalse(summary.isReady)
        XCTAssertEqual(summary.blockingCheckIDs, ["level"])
    }

    func testTheListOfBlockingChecksIsCutToItsLimits() {
        XCTAssertEqual(WatchReadinessSummary.maximumBlockingChecks, 8)
        XCTAssertEqual(WatchReadinessSummary.maximumIdentifierLength, 64)
        let many = (1...20).map { "check\($0)" }
        let summary = WatchReadinessSummary(isReady: false, passedCheckCount: 0, totalCheckCount: 20, blockingCheckIDs: many)
        XCTAssertEqual(summary.blockingCheckIDs, Array(many.prefix(8)))

        let long = String(repeating: "é", count: 200)
        let cut = WatchReadinessSummary(isReady: false, passedCheckCount: 0, totalCheckCount: 1, blockingCheckIDs: [long])
        XCTAssertEqual(cut.blockingCheckIDs, [String(repeating: "é", count: 64)])
    }

    func testNoChecksIsNotReadyAndCountsNothing() {
        XCTAssertFalse(WatchReadinessSummary.noChecks.isReady)
        XCTAssertEqual(WatchReadinessSummary.noChecks.passedCheckCount, 0)
        XCTAssertEqual(WatchReadinessSummary.noChecks.totalCheckCount, 0)
        XCTAssertEqual(WatchReadinessSummary.noChecks.failingCheckCount, 0)
        XCTAssertEqual(WatchReadinessSummary.noChecks.blockingCheckIDs, [])
    }

    func testTheSameRepairsApplyToASummaryThatArrives() {
        let readiness = #"{"isReady":true,"passedCheckCount":12,"totalCheckCount":6,"blockingCheckIDs":["level"]}"#
        let message = #"{"kind":"captureState","state":{"phase":"setup","readiness":\#(readiness)}}"#
        let expected = WatchCaptureState(phase: .setup, readiness: WatchReadinessSummary(
            isReady: false, passedCheckCount: 6, totalCheckCount: 6, blockingCheckIDs: ["level"]))
        XCTAssertDecoded(Outcomes.decoding(json: Fixtures.json(message: message)),
                         WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .captureState(expected)))
    }

    func testAnArrivingSummaryWithoutAListOfBlockingChecksHasNone() {
        let message = #"{"kind":"captureState","state":{"phase":"armed","readiness":{"isReady":true,"passedCheckCount":6,"totalCheckCount":6}}}"#
        let expected = WatchCaptureState(phase: .armed, readiness: WatchReadinessSummary(isReady: true, passedCheckCount: 6, totalCheckCount: 6))
        XCTAssertDecoded(Outcomes.decoding(json: Fixtures.json(message: message)),
                         WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .captureState(expected)))
    }

    // MARK: WatchCaptureState and WatchCapturePhase

    func testACaptureStateIsAPhaseAndAReadinessSummary() {
        var state = WatchCaptureState(phase: .setup, readiness: Fixtures.readinessSamples[3])
        XCTAssertEqual(state.phase, .setup)
        XCTAssertEqual(state.readiness, Fixtures.readinessSamples[3])
        state.phase = .armed
        state.readiness = Fixtures.readinessSamples[1]
        XCTAssertEqual(state, WatchCaptureState(phase: .armed, readiness: Fixtures.readinessSamples[1]))

        XCTAssertEqual(WatchCaptureState.inactive.phase, .inactive)
        XCTAssertEqual(WatchCaptureState.inactive.readiness, .noChecks)
    }

    /// Contract B5: the capture flow is "setup → calibrating → armed → recording → reviewing". CaptureKit's flow
    /// has those five plus `checking` (the live checks run before the calibration) and its two endings without a
    /// clip, `cancelled` and `failed`. The Watch sees all eight, after `inactive` for when the phone is not on
    /// the capture screen. (`WatchCapturePhaseAlignmentTests` compares the tokens with CaptureKit's own.)
    func testThePhasesAreTheCaptureFlowsStatesPlusInactive() {
        XCTAssertEqual(WatchCapturePhase.allCases,
                       [.inactive, .setup, .checking, .calibrating, .armed, .recording, .reviewing, .cancelled, .failed])
    }

    // MARK: WatchCheckpointKind and WatchHapticStyle

    func testEveryCheckpointHasItsTap() {
        let expected: [WatchCheckpointKind: WatchHapticStyle] = [
            .calibrationComplete: .success,
            .armed: .success,
            .recordingStarted: .start,
            .recordingStopped: .stop,
            .captureCancelled: .failure,
            .analysisFinished: .notification,
            .formCheck: .notification,
        ]
        XCTAssertEqual(expected.count, WatchCheckpointKind.allCases.count)
        for kind in WatchCheckpointKind.allCases {
            XCTAssertEqual(kind.haptic, expected[kind], kind.rawValue)
        }
    }

    func testStartingStoppingAndCancellingFeelDifferent() {
        let taps = [WatchCheckpointKind.recordingStarted, .recordingStopped, .captureCancelled].map(\.haptic)
        XCTAssertEqual(Set(taps).count, 3)
    }

    /// The analysis may end in a result or in a refusal, so its tap takes no side.
    func testTheEndOfAnAnalysisIsNeitherASuccessNorAFailureTap() {
        XCTAssertEqual(WatchCheckpointKind.analysisFinished.haptic, .notification)
    }

    func testEveryTapStyleIsUsedAndNamedAfterItsSystemTap() {
        XCTAssertEqual(Set(WatchCheckpointKind.allCases.map(\.haptic)), Set(WatchHapticStyle.allCases))
        XCTAssertEqual(WatchHapticStyle.allCases.map(\.rawValue), ["notification", "start", "stop", "success", "failure"])
    }
}
