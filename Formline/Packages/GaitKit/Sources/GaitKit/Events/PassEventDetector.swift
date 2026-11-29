import Core
import Foundation

/// One contact of one foot, tied to frames of the track.
struct FootContact: Sendable, Equatable {
    var passIndex: Int
    var side: BodySide
    var initialContact: GaitEvent
    var toeOff: GaitEvent?
    /// The keypoints that decided the two events (for the central-frame rule).
    var contactJoint: JointName
    var toeOffJoint: JointName?
}

/// What event detection needs to know about one pass.
struct PassKinematics: Sendable, Equatable {
    var pass: RunPass
    /// The runner's speed over the ground in pixels per second (hip travel outdoors, belt speed on a treadmill).
    var runningSpeedPixelsPerSecond: Double
    /// Thigh + shank in pixels.
    var legLengthPixels: Double
    /// Velocity of the ground along the direction of travel: 0 overground, −(belt speed) on a treadmill.
    var groundForwardVelocity: Double
}

/// Runs `FootEventDetector` for both feet of one pass and ties each event to the nearest frame.
struct PassEventDetector: Sendable {
    let configuration: GaitConfiguration
    let usesFootKeypoints: Bool

    func contacts(track: PoseTrack, rejected: Set<Int>, axes: GravityAxes, kinematics: PassKinematics) -> [FootContact] {
        let frames = track.frames
        let span = kinematics.pass.firstFrameIndex...kinematics.pass.lastFrameIndex
        guard span.lowerBound >= 0, span.upperBound < frames.count,
              let timeline = PassTimeline(frames: frames[span], nominalFPS: track.nominalFPS),
              kinematics.runningSpeedPixelsPerSecond >= configuration.minimumRunningSpeedLegLengthsPerSecond * kinematics.legLengthPixels,
              kinematics.legLengthPixels > 0 else { return [] }
        let sampler = JointSampler(frames: frames, span: span, rejected: rejected, minimumConfidence: configuration.minimumSampleConfidence)
        let builder = FootSignalBuilder(configuration: configuration)
        let detector = FootEventDetector(configuration: configuration, usesFootKeypoints: usesFootKeypoints)

        var result: [FootContact] = []
        for side in BodySide.allCases {
            let runs = builder.signals(side: side, usesFootKeypoints: usesFootKeypoints, sampler: sampler, timeline: timeline, axes: axes,
                                       forwardSign: kinematics.pass.direction.sign, groundForwardVelocity: kinematics.groundForwardVelocity)
            for signals in runs {
                let detected = detector.contacts(in: signals, runningSpeed: kinematics.runningSpeedPixelsPerSecond,
                                                 legLength: kinematics.legLengthPixels)
                for contact in detected {
                    let landing = event(.initialContact, contact.initialContact, side: side, frames: frames, span: span)
                    let leaving = contact.toeOff.map { event(.toeOff, $0, side: side, frames: frames, span: span) }
                    result.append(FootContact(passIndex: kinematics.pass.index, side: side, initialContact: landing, toeOff: leaving,
                                              contactJoint: contact.initialContact.joint, toeOffJoint: contact.toeOff?.joint))
                }
            }
        }
        return result.sorted { ($0.initialContact.time, $0.side.rawValue) < ($1.initialContact.time, $1.side.rawValue) }
    }

    /// `frameIndex` is the frame nearest in time within the pass; `keypointConfidence` is the deciding keypoint's
    /// confidence in that frame (0 when it was not detected there).
    private func event(_ kind: GaitEventKind, _ detected: DetectedEvent, side: BodySide, frames: [PoseFrame], span: ClosedRange<Int>) -> GaitEvent {
        let index = Self.nearestFrame(to: detected.time, frames: frames, span: span)
        return GaitEvent(kind: kind, side: side, frameIndex: index, time: detected.time, keypointConfidence: frames[index].confidence(detected.joint))
    }

    /// Binary search over the (ascending) timestamps of the pass.
    static func nearestFrame(to time: TimeInterval, frames: [PoseFrame], span: ClosedRange<Int>) -> Int {
        var low = span.lowerBound
        var high = span.upperBound
        while low < high {
            let middle = (low + high) / 2
            if frames[middle].timestamp < time { low = middle + 1 } else { high = middle }
        }
        // `low` is the first frame at or after `time`; the one before may be closer.
        if low > span.lowerBound, abs(frames[low - 1].timestamp - time) <= abs(frames[low].timestamp - time) { return low - 1 }
        return low
    }
}
