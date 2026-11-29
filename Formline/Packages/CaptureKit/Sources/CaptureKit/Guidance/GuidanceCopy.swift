import Core
import Foundation

/// The spoken script. Sentences are short, plain, and say one thing: the runner hears them from across a room
/// or a road, over a treadmill.
enum GuidanceCopy {
    static let checking = "Prop the phone at hip height, side-on to where you will run, then step into the picture."
    static let calibrating = "Good. Stand still and face the way you will run."
    static let checkingAgain = "Let's check the picture again."
    static let recording = "Recording."
    static let doneTreadmill = "Done. You can slow down."
    static let doneOutdoor = "Done. Got your run."
    static let cancelled = "Capture cancelled."
    static let failed = "That did not work. Let's try again."
    static let noPass = "I did not see you run past. Let's try again."

    static func armed(environment: CaptureEnvironment, countdownSeconds: Int) -> String {
        let wait = countdownSeconds > 0 ? "Recording starts in \(spoken(seconds: countdownSeconds))." : "Recording starts now."
        switch environment {
        case .treadmill: return "Got it. Start the belt and settle into your pace. \(wait)"
        case .outdoor: return "Got it. Walk out of the picture, then run past at an easy pace. \(wait)"
        }
    }

    static func spoken(seconds: Int) -> String {
        seconds == 1 ? "1 second" : "\(seconds) seconds"
    }

    /// Countdown numbers that are spoken (the rest of the countdown is silent).
    static let spokenCountdownNumbers: ClosedRange<Int> = 1...3

    static func countdown(_ number: Int) -> String { "\(number)" }

    /// Every fixed sentence plus one rendering of every templated one, for the copy lint.
    static var all: [String] {
        var phrases = [checking, calibrating, checkingAgain, recording, doneTreadmill, doneOutdoor, cancelled, failed, noPass]
        for environment in CaptureEnvironment.allCases {
            for seconds in [0, 1, 5, 20] { phrases.append(armed(environment: environment, countdownSeconds: seconds)) }
        }
        phrases += spokenCountdownNumbers.map(countdown)
        return phrases
    }
}
