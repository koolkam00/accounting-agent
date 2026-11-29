import Core
import XCTest
@testable import CaptureKit

/// Task rule: "`GuidanceScript` (state changes and failing checks → short spoken phrases, rate-limited, copy
/// passes CopySafety)".
final class GuidanceScriptTests: XCTestCase {
    private let evaluator = LiveCheckEvaluator()

    private func results(_ change: (inout LiveCheckInput) -> Void) -> [LiveCheckResult] {
        var input = LiveCheckInput.ideal()
        change(&input)
        return evaluator.evaluate(input)
    }

    // MARK: State changes

    func testEveryStateChangeOnATreadmillHasItsPhrase() {
        var script = GuidanceScript(environment: .treadmill)
        XCTAssertEqual(script.stateChanged(from: .setup, to: .checking, at: 0)?.text,
                       "Prop the phone at hip height, side-on to where you will run, then step into the picture.")
        XCTAssertEqual(script.stateChanged(from: .checking, to: .calibrating, at: 5)?.text, "Good. Stand still and face the way you will run.")
        XCTAssertEqual(script.stateChanged(from: .calibrating, to: .armed, countdownSeconds: 20, at: 7)?.text,
                       "Got it. Start the belt and settle into your pace. Recording starts in 20 seconds.")
        XCTAssertEqual(script.stateChanged(from: .armed, to: .recording, at: 27)?.text, "Recording.")
        XCTAssertEqual(script.stateChanged(from: .recording, to: .reviewing, at: 37)?.text, "Done. You can slow down.")
    }

    func testOutdoorPhrasesAndEndings() {
        var script = GuidanceScript(environment: .outdoor)
        XCTAssertEqual(script.stateChanged(from: .calibrating, to: .armed, countdownSeconds: 5, at: 0)?.text,
                       "Got it. Walk out of the picture, then run past at an easy pace. Recording starts in 5 seconds.")
        XCTAssertEqual(script.stateChanged(from: .recording, to: .reviewing, at: 20)?.text, "Done. Got your run.")
        XCTAssertEqual(script.stateChanged(from: .recording, to: .cancelled, at: 21)?.text, "Capture cancelled.")
        XCTAssertEqual(script.stateChanged(from: .recording, to: .failed(.recorderFailed), at: 22)?.text, "That did not work. Let's try again.")
        XCTAssertEqual(script.stateChanged(from: .recording, to: .failed(.noPassRecorded), at: 23)?.text, "I did not see you run past. Let's try again.")
        XCTAssertEqual(GuidanceCopy.armed(environment: .outdoor, countdownSeconds: 1),
                       "Got it. Walk out of the picture, then run past at an easy pace. Recording starts in 1 second.")
        XCTAssertTrue(GuidanceCopy.armed(environment: .treadmill, countdownSeconds: 0).hasSuffix("Recording starts now."))
    }

    func testStateChangesAreAnnouncementsThatCutIn() {
        var script = GuidanceScript(environment: .treadmill)
        let phrase = script.stateChanged(from: .armed, to: .recording, at: 0)
        XCTAssertEqual(phrase?.kind, .stateChange)
        XCTAssertEqual(phrase?.interruptsSpeech, true)
        XCTAssertNil(script.stateChanged(from: .recording, to: .recording, at: 1), "no change, nothing to say")
        XCTAssertNil(script.stateChanged(from: .checking, to: .setup, at: 2))
        XCTAssertFalse(GuidancePhrase(text: "3", kind: .countdown).interruptsSpeech)
        XCTAssertFalse(GuidancePhrase(text: "x", kind: .checkHint).interruptsSpeech)
    }

    /// Dropping back to checking and returning to calibrating must not replay the whole instruction.
    func testFallingBackIsShortAndCalibratingIsOnlyExplainedOnce() {
        var script = GuidanceScript(environment: .treadmill)
        XCTAssertNotNil(script.stateChanged(from: .checking, to: .calibrating, at: 0))
        XCTAssertEqual(script.stateChanged(from: .calibrating, to: .checking, at: 1)?.text, "Let's check the picture again.")
        XCTAssertNil(script.stateChanged(from: .checking, to: .calibrating, at: 2))
        XCTAssertEqual(script.stateChanged(from: .armed, to: .checking, at: 9)?.text, "Let's check the picture again.")
    }

    // MARK: Hints

    func testTheMostImportantFailingCheckIsExplainedFirst() {
        var script = GuidanceScript(environment: .treadmill)
        // Height missing AND nobody in the picture: what is typed in comes first (the runner is still at the phone).
        let failing = results { $0.runnerHeightCm = nil; $0.pose = nil; $0.peopleCount = 0 }
        XCTAssertEqual(script.hint(for: failing, state: .checking, at: 10)?.text, "Enter your height on the phone.")
        let phrase = script.hint(for: failing, state: .checking, at: 14)
        XCTAssertEqual(phrase?.text, "Step into the picture.", "the next most important, since the first was just said")
        XCTAssertEqual(phrase?.kind, .checkHint)
    }

    /// Rate limit: at least 4 s between any two hints; the same hint not again within 12 s.
    func testHintsAreRateLimited() {
        XCTAssertEqual(GuidanceScript.Configuration().minimumGapSeconds, 4)
        XCTAssertEqual(GuidanceScript.Configuration().repeatAfterSeconds, 12)
        var script = GuidanceScript(environment: .treadmill)
        let failing = results { $0.pose = nil; $0.peopleCount = 0 }
        var spokenAt: [Double] = []
        // Fifteen evaluations a second for 30 s.
        for step in 0..<450 {
            let time = Double(step) / 15
            if script.hint(for: failing, state: .checking, at: time) != nil { spokenAt.append(time) }
        }
        XCTAssertEqual(spokenAt, [0, 12, 24], "one failing check: its hint every 12 s, not 450 times")

        var two = GuidanceScript(environment: .treadmill)
        let twoFailing = results { $0.pose = nil; $0.peopleCount = 0; $0.motion = .held(rollDegrees: 20) }
        var said: [(Double, String)] = []
        // Fifteen evaluations a second for 17 s.
        for step in 0..<255 {
            let time = Double(step) / 15
            if let phrase = two.hint(for: twoFailing, state: .checking, at: time) { said.append((time, phrase.text)) }
        }
        XCTAssertEqual(said.map(\.1), ["Straighten the phone until it stands upright.", "Step into the picture.",
                                       "Straighten the phone until it stands upright.", "Step into the picture."])
        XCTAssertEqual(said.map(\.0), [0, 4, 12, 16])
        for (earlier, later) in zip(said, said.dropFirst()) {
            XCTAssertGreaterThanOrEqual(later.0 - earlier.0, 4)
        }
    }

    func testNoHintRightAfterAnAnnouncement() {
        var script = GuidanceScript(environment: .treadmill)
        let failing = results { $0.pose = nil; $0.peopleCount = 0 }
        _ = script.stateChanged(from: .setup, to: .checking, at: 100)
        XCTAssertNil(script.hint(for: failing, state: .checking, at: 101), "let the announcement finish")
        XCTAssertNil(script.hint(for: failing, state: .checking, at: 103.9))
        XCTAssertNotNil(script.hint(for: failing, state: .checking, at: 104))
    }

    func testNothingIsSaidAboutChecksWhileArmedOrRecordingOrWhenAllIsWell() {
        var script = GuidanceScript(environment: .outdoor)
        let failing = results { $0.pose = nil; $0.peopleCount = 0 }
        for state in [CaptureFlowState.setup, .armed, .recording, .reviewing, .cancelled, .failed(.recorderFailed)] {
            XCTAssertNil(script.hint(for: failing, state: state, at: 50), "\(state)")
        }
        XCTAssertNotNil(script.hint(for: failing, state: .calibrating, at: 50))
        var quiet = GuidanceScript(environment: .treadmill)
        XCTAssertNil(quiet.hint(for: evaluator.evaluate(.ideal()), state: .checking, at: 0))
    }

    /// Warnings need no action, so they are not spoken; an advisory failure is, once nothing blocks.
    func testWarningsAreSilentAndAdvisoryFailuresComeAfterBlockingOnes() {
        var script = GuidanceScript(environment: .treadmill)
        let warned = results { $0.selectedFrameRate = 60; $0.peopleCount = 2 }
        XCTAssertNil(script.hint(for: warned, state: .checking, at: 0))
        let dark = results { $0.exposureDurationSeconds = 1.0 / 30; $0.motion = .held(rollDegrees: 20) }
        XCTAssertEqual(script.hint(for: dark, state: .checking, at: 0)?.text, "Straighten the phone until it stands upright.")
        XCTAssertEqual(script.hint(for: dark, state: .checking, at: 4)?.text, "Move to brighter light.")
    }

    // MARK: Countdown

    func testTheLastThreeSecondsAreCountedAloudOnceEach() {
        var script = GuidanceScript(environment: .treadmill)
        _ = script.stateChanged(from: .calibrating, to: .armed, countdownSeconds: 20, at: 0)
        var said: [String] = []
        for step in 0..<300 {
            let time = Double(step) / 15
            let remaining = Int((20 - time).rounded(.up))
            if let phrase = script.countdown(secondsRemaining: remaining, at: time) {
                XCTAssertEqual(phrase.kind, .countdown)
                said.append(phrase.text)
            }
        }
        XCTAssertEqual(said, ["3", "2", "1"])
    }

    func testTheCountdownDoesNotTalkOverTheArmedAnnouncement() {
        var script = GuidanceScript(environment: .outdoor)
        _ = script.stateChanged(from: .calibrating, to: .armed, countdownSeconds: 5, at: 0)
        XCTAssertNil(script.countdown(secondsRemaining: 3, at: 2))
        XCTAssertNil(script.countdown(secondsRemaining: 2, at: 3))
        XCTAssertEqual(script.countdown(secondsRemaining: 1, at: 4)?.text, "1")
        XCTAssertNil(script.countdown(secondsRemaining: 0, at: 5))
    }

    // MARK: Copy

    /// Hard constraint (contract A.11): no banned wording in anything shown or spoken.
    func testAllCopyPassesCopySafety() {
        let strings = CaptureCopy.allUserFacingStrings
        XCTAssertGreaterThan(strings.count, 130, "titles, labels, messages, hints, failures and the spoken script")
        for text in strings {
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
            XCTAssertFalse(text.isEmpty)
            XCTAssertEqual(text, text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // The lint itself bites.
        XCTAssertFalse(CopySafety.isClean("This will prevent injury."))
    }

    /// The same lint over everything the evaluator actually emits across a sweep of situations.
    func testEverythingTheEvaluatorSaysIsCleanAndEveryFailureTellsTheRunnerWhatToDo() {
        var inputs: [LiveCheckInput] = [.ideal(), .ideal(environment: .outdoor)]
        inputs.append(LiveCheckInput(frameSize: TestFigure.frame, environment: .treadmill))
        for share in [0.1, 0.4, 0.85, 0.95] { inputs.append(.ideal(pose: TestFigure.standing(heightShare: share))) }
        for yaw in [10.0, 40] { inputs.append(.ideal(pose: TestFigure.standing(heightShare: 0.55, yawDegrees: yaw))) }
        for roll in [5.0, 20] { var input = LiveCheckInput.ideal(); input.motion = .held(rollDegrees: roll, tiltDegrees: -roll, steadiness: 0.5); inputs.append(input) }
        for results in inputs.map(evaluator.evaluate) {
            for result in results {
                XCTAssertEqual(CopySafety.violations(in: result.message), [], result.message)
                if let hint = result.hint { XCTAssertEqual(CopySafety.violations(in: hint), [], hint) }
                if result.state == .fail { XCTAssertNotNil(result.hint, "\(result.id): \(result.message)") }
                XCTAssertTrue(CaptureCopy.allUserFacingStrings.contains(result.message))
            }
        }
    }

    /// Spoken phrases are short: nothing over 100 characters, hints under 80.
    func testSpokenPhrasesAreShort() {
        for phrase in GuidanceCopy.all { XCTAssertLessThanOrEqual(phrase.count, 100, phrase) }
        for wording in LiveCheckWording.allCases {
            if let hint = wording.hint { XCTAssertLessThanOrEqual(hint.count, 80, hint) }
        }
    }
}
