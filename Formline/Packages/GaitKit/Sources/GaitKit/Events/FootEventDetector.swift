import Core
import Foundation

/// An event before it is tied to a frame: its interpolated time and the keypoint that decided it.
struct DetectedEvent: Sendable, Equatable {
    var time: TimeInterval
    var joint: JointName
}

struct DetectedContact: Sendable, Equatable {
    var initialContact: DetectedEvent
    var toeOff: DetectedEvent?
}

/// Finds one foot's contacts in one run of samples (spec §4.6.2–3).
///
/// A foot alternates swing → contact → toe-off → swing. Swing is unmistakable (the foot moves forward over the
/// ground at up to twice running speed), so it frames the two spec criteria and keeps noise from inventing events.
///
/// **Initial contact** (`contactTime`) — after a swing, the first sample at which the landing keypoint's vertical
/// velocity has crossed ~0 from downward AND its horizontal velocity has dropped to ground speed proves a
/// contact. A symmetric smoothing window reports "velocity ≈ 0" late (by up to half its width), and without
/// FootPose the keypoint is the ankle, which only comes to rest when the foot is FLAT, 30–70 ms after a
/// heel-first or toe-first contact. So the contact is timed further back, at the later of
/// (a) the keypoint's forward speed over the ground dropping below a share of running speed
///     ("the foot's horizontal velocity drops toward ground speed") and
/// (b) the keypoint coming within a small band of the level it settles at ("at its local minimum vertical position").
///
/// **Toe-off** (`ToeOffSearch`) — the push-off keypoint's upward velocity exceeds the threshold
/// (0.5 leg lengths/s) after at least 80 ms of stance.
struct FootEventDetector: Sendable {
    let configuration: GaitConfiguration
    let usesFootKeypoints: Bool

    /// - Parameters:
    ///   - runningSpeed: the runner's speed over the ground, pixels per second (> 0).
    ///   - legLength: thigh + shank, pixels (> 0).
    func contacts(in signals: FootSignals, runningSpeed: Double, legLength: Double) -> [DetectedContact] {
        let count = signals.times.count
        guard count > 1, runningSpeed > 0, legLength > 0 else { return [] }
        let swingSpeed = configuration.swingSpeedShareOfRunningSpeed * runningSpeed
        let contactShare = usesFootKeypoints ? configuration.footContactSpeedShareOfRunningSpeed : configuration.ankleContactSpeedShareOfRunningSpeed
        let plantedSpeed = contactShare * runningSpeed
        let settledDescent = configuration.contactVerticalSpeedLegLengthsPerSecond * legLength
        let toeOffSearch = ToeOffSearch(configuration: configuration, usesFootKeypoints: usesFootKeypoints, signals: signals,
                                        runningSpeed: runningSpeed, legLength: legLength)

        var result: [DetectedContact] = []
        var armedAt: Int?
        var index = 0
        while index < count {
            guard let armed = armedAt else {
                if signals.landingForwardSpeed[index] > swingSpeed { armedAt = index }
                index += 1
                continue
            }
            let settled = signals.landingDescentSpeed[index] <= settledDescent
            let planted = abs(signals.landingForwardSpeed[index]) <= plantedSpeed
            guard settled, planted, index > armed else {
                index += 1
                continue
            }
            let time = contactTime(in: signals, settledAt: index, swingAt: armed, plantedSpeed: plantedSpeed, legLength: legLength)
            let found = toeOffSearch.toeOff(contactTime: time, from: index + 1)
            // The keypoint that landed: the lower one AT the contact (by the time it has settled both are down).
            let landingSample = min(index, max(0, Int(((time - signals.times[0]) / signals.dt).rounded())))
            result.append(DetectedContact(initialContact: DetectedEvent(time: time, joint: signals.landingJoint[landingSample]), toeOff: found.event))
            armedAt = nil
            index = max(index + 1, found.resumeAt)
        }
        return result
    }

    /// Walks back from the sample at which the keypoint has settled to the contact (see the type's documentation).
    private func contactTime(in signals: FootSignals, settledAt settled: Int, swingAt swing: Int, plantedSpeed: Double,
                             legLength: Double) -> TimeInterval {
        // (a) "the foot's horizontal velocity drops toward ground speed".
        var slow = settled
        while slow > swing, signals.landingForwardSpeed[slow - 1] <= plantedSpeed { slow -= 1 }
        var slowTime = signals.times[slow]
        if slow > swing {
            let before = signals.landingForwardSpeed[slow - 1]
            slowTime = signals.times[slow - 1] + (before - plantedSpeed) / (before - signals.landingForwardSpeed[slow]) * signals.dt
        }
        // (b) "at its local minimum vertical position": within a small band of the level the keypoint settles at.
        let settleEnd = min(signals.times.count - 1, settled + signals.halfWindow)
        let level = Stats.median(Array(signals.landingLowness[settled...settleEnd])) ?? signals.landingLowness[settled]
        let band = configuration.contactHeightLegLengths * legLength
        var low = settled
        while low > swing, level - signals.landingLowness[low - 1] <= band { low -= 1 }
        var lowTime = signals.times[low]
        if low > swing {
            let above = level - signals.landingLowness[low - 1]
            let inside = level - signals.landingLowness[low]
            lowTime = signals.times[low - 1] + (above - band) / (above - inside) * signals.dt
        }
        return min(signals.times[settled], max(slowTime, lowTime))
    }
}
