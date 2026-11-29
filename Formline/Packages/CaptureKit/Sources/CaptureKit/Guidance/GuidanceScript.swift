import Core
import Foundation

/// Decides what is said during a capture: state changes and failing checks become short spoken phrases.
///
/// - A state change is always announced, at once.
/// - While checking or calibrating, the most important failing check is explained: blocking checks before
///   advisory ones, in `LiveCheckID.allCases` order. Hints are rate-limited: at least `minimumGapSeconds`
///   between any two, and the same hint is not repeated within `repeatAfterSeconds`.
/// - While armed, the last three seconds of the countdown are counted aloud.
/// - Nothing about checks is said while armed or recording: the runner is busy running.
///
/// A value type with no clock of its own: pass the capture time in.
public struct GuidanceScript: Sendable, Equatable {
    public struct Configuration: Sendable, Equatable {
        /// Shortest pause between two hints, seconds.
        public var minimumGapSeconds: TimeInterval = 4
        /// The same hint is not said again sooner than this, seconds.
        public var repeatAfterSeconds: TimeInterval = 12
        /// Pause after a state-change announcement before any hint, seconds (lets the announcement finish).
        public var quietAfterAnnouncementSeconds: TimeInterval = 4

        public init() {}
    }

    public let environment: CaptureEnvironment
    public let configuration: Configuration
    private var lastSpokenAt: TimeInterval?
    private var quietUntil: TimeInterval?
    private var lastSaid: [String: TimeInterval] = [:]
    private var lastCountdownNumber: Int?
    private var hasCalibratedBefore = false

    public init(environment: CaptureEnvironment, configuration: Configuration = Configuration()) {
        self.environment = environment
        self.configuration = configuration
    }

    /// The announcement for entering `state`, or `nil` when there is nothing to say (`setup`).
    /// - Parameters:
    ///   - previous: the state being left.
    ///   - countdownSeconds: length of the armed countdown, for the `armed` announcement.
    public mutating func stateChanged(from previous: CaptureFlowState, to state: CaptureFlowState, countdownSeconds: Int = 0,
                                      at time: TimeInterval) -> GuidancePhrase? {
        guard previous != state else { return nil }
        let text: String?
        switch state {
        case .setup: text = nil
        case .checking: text = (previous == .calibrating || previous == .armed) ? GuidanceCopy.checkingAgain : GuidanceCopy.checking
        case .calibrating:
            // Dropping back and forth between checking and calibrating must not repeat the full sentence each time.
            text = hasCalibratedBefore ? nil : GuidanceCopy.calibrating
            hasCalibratedBefore = true
        case .armed: text = GuidanceCopy.armed(environment: environment, countdownSeconds: countdownSeconds)
        case .recording: text = GuidanceCopy.recording
        case .reviewing: text = environment == .treadmill ? GuidanceCopy.doneTreadmill : GuidanceCopy.doneOutdoor
        case .cancelled: text = GuidanceCopy.cancelled
        case .failed(let reason): text = reason == .noPassRecorded ? GuidanceCopy.noPass : GuidanceCopy.failed
        }
        lastCountdownNumber = nil
        guard let text else { return nil }
        lastSpokenAt = time
        quietUntil = time + configuration.quietAfterAnnouncementSeconds
        return GuidancePhrase(text: text, kind: .stateChange)
    }

    /// At most one hint for the current check results, or `nil` when nothing should be said now.
    public mutating func hint(for results: [LiveCheckResult], state: CaptureFlowState, at time: TimeInterval) -> GuidancePhrase? {
        guard state == .checking || state == .calibrating else { return nil }
        if let quietUntil, time < quietUntil { return nil }
        if let lastSpokenAt, time - lastSpokenAt < configuration.minimumGapSeconds { return nil }
        let failing = results.filter { $0.blocksCapture && $0.state == .fail }
            + results.filter { $0.severity == .advisory && $0.state == .fail }
        for result in failing {
            guard let hint = result.hint else { continue }
            if let saidAt = lastSaid[hint], time - saidAt < configuration.repeatAfterSeconds { continue }
            lastSaid[hint] = time
            lastSpokenAt = time
            return GuidancePhrase(text: hint, kind: .checkHint)
        }
        return nil
    }

    /// "3", "2", "1" as the armed countdown runs out; each number once.
    public mutating func countdown(secondsRemaining: Int, at time: TimeInterval) -> GuidancePhrase? {
        guard GuidanceCopy.spokenCountdownNumbers.contains(secondsRemaining), secondsRemaining != lastCountdownNumber else { return nil }
        // Do not talk over the armed announcement.
        if let quietUntil, time < quietUntil { return nil }
        lastCountdownNumber = secondsRemaining
        lastSpokenAt = time
        return GuidancePhrase(text: GuidanceCopy.countdown(secondsRemaining), kind: .countdown)
    }
}
