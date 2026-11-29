import Core
import Foundation

/// Finds the toe-off that ends one stance (spec §4.6.3: "the toe's (or ankle's) vertical velocity exceeds a
/// threshold (configurable, default 0.5 leg-lengths/s) after ≥ 80 ms of stance").
///
/// Three variants, by what the push-off keypoint is:
/// - **FootPose (big toe).** The spec criterion, made robust against noise: a planted toe does not travel, so an
///   upward-velocity crossing only counts once the toe has also started to move forward over the ground. On
///   clean data the vertical crossing is the later of the two and the result is exactly the spec rule.
/// - **Ankle, refined (default).** The ankle already rises at heel-off, about half-way through stance, so the
///   spec criterion on the ankle reads roughly 100 ms early. It is kept as a gate ("the heel has lifted") and the
///   toe-off is timed by the ankle's forward speed over the ground reaching a share of running speed: while the
///   toe is planted the ankle is tethered to it; once the foot leaves, the ankle catches up with the body.
/// - **Ankle, literal** (`refinesAnkleToeOffWithForwardSpeed == false`): the first threshold crossing.
struct ToeOffSearch: Sendable {
    let configuration: GaitConfiguration
    let usesFootKeypoints: Bool
    let signals: FootSignals
    let runningSpeed: Double
    let legLength: Double

    private var riseThreshold: Double { configuration.toeOffVerticalSpeedLegLengthsPerSecond * legLength }

    /// - Parameters:
    ///   - start: first sample after the one that proved the contact.
    /// - Returns: the toe-off (or `nil` when the stance never ends in view) and the sample to continue from.
    func toeOff(contactTime: TimeInterval, from start: Int) -> (event: DetectedEvent?, resumeAt: Int) {
        let count = signals.times.count
        let eligibleTime = contactTime + configuration.minimumStanceSeconds
        // Contacts longer than the plausible maximum are still paired (and then rejected as implausible timing);
        // beyond twice that the stance is abandoned.
        let deadline = contactTime + 2 * configuration.maximumContactSeconds
        guard let first = (start..<count).first(where: { signals.times[$0] >= eligibleTime }) else { return (nil, count) }
        var last = first
        while last + 1 < count, signals.times[last + 1] <= deadline { last += 1 }
        guard signals.times[first] <= deadline else { return (nil, first) }

        let found: (time: TimeInterval, index: Int)?
        if usesFootKeypoints {
            found = toeLeaving(first: first, last: last)
        } else if configuration.refinesAnkleToeOffWithForwardSpeed {
            found = ankleCatchingUp(first: first, last: last)
        } else {
            found = firstRise(first: first, last: last)
        }
        guard let found else { return (nil, last + 1) }
        return (DetectedEvent(time: max(found.time, eligibleTime), joint: signals.pushOffJoint), found.index)
    }

    /// Time at which `values` rose through `level` between samples `index − 1` and `index`. When the sample before
    /// was already at or above the level, the crossing happened no later than that sample, and its time is returned
    /// (callers combine it with the other criterion and with the 80 ms rule by taking the latest).
    private func risingCrossing(_ values: [Double], level: Double, at index: Int) -> TimeInterval {
        guard index > 0 else { return signals.times[index] }
        let before = values[index - 1]
        guard before < level, values[index] > before else { return signals.times[index - 1] }
        return signals.times[index - 1] + (level - before) / (values[index] - before) * signals.dt
    }

    /// FootPose: the toe starts to travel, then (or at the same time) rises faster than the threshold.
    private func toeLeaving(first: Int, last: Int) -> (time: TimeInterval, index: Int)? {
        let swingSpeed = configuration.swingSpeedShareOfRunningSpeed * runningSpeed
        let plantedSpeed = configuration.footContactSpeedShareOfRunningSpeed * runningSpeed
        guard let swinging = (first...last).first(where: { signals.pushOffForwardSpeed[$0] >= swingSpeed }) else { return nil }
        var leaving = swinging
        while leaving > first, signals.pushOffForwardSpeed[leaving - 1] > plantedSpeed { leaving -= 1 }
        let leavingTime = risingCrossing(signals.pushOffForwardSpeed, level: plantedSpeed, at: leaving)
        guard let rising = (leaving...last).first(where: { signals.pushOffRiseSpeed[$0] > riseThreshold }) else { return nil }
        let risingTime = risingCrossing(signals.pushOffRiseSpeed, level: riseThreshold, at: rising)
        return (max(leavingTime, risingTime), max(rising, swinging))
    }

    /// Ankle, refined: the spec criterion is the gate; the forward speed times the event.
    private func ankleCatchingUp(first: Int, last: Int) -> (time: TimeInterval, index: Int)? {
        let leavingSpeed = configuration.ankleToeOffSpeedShareOfRunningSpeed * runningSpeed
        guard let lifted = (first...last).first(where: { signals.pushOffRiseSpeed[$0] > riseThreshold }) else { return nil }
        let liftedTime = risingCrossing(signals.pushOffRiseSpeed, level: riseThreshold, at: lifted)
        guard let leaving = (lifted...last).first(where: { signals.pushOffForwardSpeed[$0] >= leavingSpeed }) else { return nil }
        let leavingTime = risingCrossing(signals.pushOffForwardSpeed, level: leavingSpeed, at: leaving)
        return (max(liftedTime, leavingTime), leaving)
    }

    /// Ankle, literal: the first sample whose upward velocity exceeds the threshold.
    private func firstRise(first: Int, last: Int) -> (time: TimeInterval, index: Int)? {
        guard let rising = (first...last).first(where: { signals.pushOffRiseSpeed[$0] > riseThreshold }) else { return nil }
        return (risingCrossing(signals.pushOffRiseSpeed, level: riseThreshold, at: rising), rising)
    }
}
