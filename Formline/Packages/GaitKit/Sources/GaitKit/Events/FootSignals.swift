import Core
import Foundation

/// What event detection sees of one foot over one gap-free run of samples: Savitzky–Golay positions and
/// velocities in gravity-aligned axes, with the ground's own motion (the treadmill belt) already subtracted
/// from the forward speeds.
struct FootSignals: Sendable, Equatable {
    var times: [TimeInterval]
    var dt: Double
    /// Half the smoothing window, in samples.
    var halfWindow: Int

    // The landing keypoint: the heel, or the toe when it is lower (toe-first landings); the ankle without FootPose.
    /// Position along gravity; larger = lower.
    var landingLowness: [Double]
    /// Positive while the keypoint moves down.
    var landingDescentSpeed: [Double]
    /// Speed over the ground along the direction of travel; positive = forward.
    var landingForwardSpeed: [Double]
    var landingJoint: [JointName]

    // The push-off keypoint: the big toe; the ankle without FootPose.
    /// Positive while the keypoint moves up.
    var pushOffRiseSpeed: [Double]
    var pushOffForwardSpeed: [Double]
    var pushOffJoint: JointName
}

/// Builds `FootSignals` from the raw track (events use unfiltered points plus a small Savitzky–Golay window, §4.6.1).
struct FootSignalBuilder: Sendable {
    let configuration: GaitConfiguration

    /// - Parameters:
    ///   - forwardSign: +1 when the direction of travel is image-right, −1 otherwise.
    ///   - groundForwardVelocity: velocity of the ground along the direction of travel in pixels per second:
    ///     0 overground, −(belt speed) on a treadmill.
    func signals(side: BodySide, usesFootKeypoints: Bool, sampler: JointSampler, timeline: PassTimeline, axes: GravityAxes,
                 forwardSign: Double, groundForwardVelocity: Double) -> [FootSignals] {
        let window = SmoothingWindow(configuration: configuration, dt: timeline.dt)
        let maximumGap = configuration.maximumInterpolatedGapSeconds
        let landingJoints: [JointName] = usesFootKeypoints ? [.heel(side), .bigToe(side)] : [.ankle(side)]
        let pushOffJoint: JointName = usesFootKeypoints ? .bigToe(side) : .ankle(side)
        let resampled = landingJoints.map { sampler.resampled($0, onto: timeline, maximumGap: maximumGap) }
        var isValid = [Bool](repeating: true, count: timeline.count)
        for series in resampled {
            for sample in 0..<timeline.count where !series.isValid[sample] { isValid[sample] = false }
        }

        struct Kinematics {
            var lowness: [Double]
            var descentSpeed: [Double]
            var forwardSpeed: [Double]
        }
        var result: [FootSignals] = []
        for run in isValid.trueRuns where window.canFilter(count: run.count) {
            let kinematics: [Kinematics] = resampled.map { series in
                let positions = series.positions[run]
                let lowness = positions.map { axes.lowness($0) }
                let across = positions.map { axes.across($0) }
                return Kinematics(lowness: window.smoothed(lowness),
                                  descentSpeed: window.velocity(lowness),
                                  forwardSpeed: window.velocity(across).map { forwardSign * $0 - groundForwardVelocity })
            }
            let count = run.count
            var landingLowness = [Double](repeating: 0, count: count)
            var landingDescent = [Double](repeating: 0, count: count)
            var landingForward = [Double](repeating: 0, count: count)
            var landingJoint = [JointName](repeating: landingJoints[0], count: count)
            for sample in 0..<count {
                var chosen = 0
                for candidate in 1..<kinematics.count where kinematics[candidate].lowness[sample] > kinematics[chosen].lowness[sample] {
                    chosen = candidate
                }
                landingLowness[sample] = kinematics[chosen].lowness[sample]
                landingDescent[sample] = kinematics[chosen].descentSpeed[sample]
                landingForward[sample] = kinematics[chosen].forwardSpeed[sample]
                landingJoint[sample] = landingJoints[chosen]
            }
            // The push-off keypoint is the last landing joint (big toe) or the only one (ankle).
            let pushOff = kinematics[kinematics.count - 1]
            result.append(FootSignals(
                times: run.map { timeline.time($0) },
                dt: timeline.dt,
                halfWindow: window.frames / 2,
                landingLowness: landingLowness,
                landingDescentSpeed: landingDescent,
                landingForwardSpeed: landingForward,
                landingJoint: landingJoint,
                pushOffRiseSpeed: pushOff.descentSpeed.map { -$0 },
                pushOffForwardSpeed: pushOff.forwardSpeed,
                pushOffJoint: pushOffJoint))
        }
        return result
    }
}
