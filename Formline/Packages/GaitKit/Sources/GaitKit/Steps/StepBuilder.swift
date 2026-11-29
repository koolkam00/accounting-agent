import Core
import Foundation

/// Turns contacts into `Step`s: links each contact to the next contact of the other foot (closes the step) and
/// of the same foot (closes the stride) within its pass, marks the near side, and applies the rejection rules of
/// spec §4.6.4. Nothing is ever linked across two passes.
struct StepBuilder: Sendable {
    let configuration: GaitConfiguration

    /// - Parameter contacts: every contact of the clip (any order).
    func steps(contacts: [FootContact], passes: [RunPass], frames: [PoseFrame], rejectedFrames: Set<Int>, imageWidth: Double) -> [Step] {
        let ordered = contacts.sorted { ($0.initialContact.time, $0.side.rawValue) < ($1.initialContact.time, $1.side.rawValue) }
        var steps: [Step] = []
        steps.reserveCapacity(ordered.count)
        for (position, contact) in ordered.enumerated() {
            let later = ordered[(position + 1)...].filter { $0.passIndex == contact.passIndex }
            let nextSameFoot = later.first { $0.side == contact.side }?.initialContact
            var nextOtherFoot = later.first { $0.side != contact.side }?.initialContact
            // A contralateral contact that only comes after this foot has landed again is not this step's end:
            // a contact was missed in between.
            if let other = nextOtherFoot, let same = nextSameFoot, other.time > same.time { nextOtherFoot = nil }
            let nearSide = passes.first { $0.index == contact.passIndex }?.nearSide
            var step = Step(index: steps.count, passIndex: contact.passIndex, side: contact.side, isNearSide: nearSide == contact.side,
                            initialContact: contact.initialContact, toeOff: contact.toeOff,
                            nextContralateralContact: nextOtherFoot, nextIpsilateralContact: nextSameFoot)
            step.rejection = rejection(for: step, contact: contact, frames: frames, rejectedFrames: rejectedFrames, imageWidth: imageWidth)
            steps.append(step)
        }
        return steps
    }

    /// The first rule that applies, in the order the spec lists them, then the structural ones.
    func rejection(for step: Step, contact: FootContact, frames: [PoseFrame], rejectedFrames: Set<Int>, imageWidth: Double) -> StepRejection? {
        var critical: [(event: GaitEvent, joint: JointName)] = [(step.initialContact, contact.contactJoint)]
        if let toeOff = step.toeOff, let joint = contact.toeOffJoint { critical.append((toeOff, joint)) }

        // §4.6.4 "Discard steps where critical-frame keypoint confidence is < 0.3".
        if critical.contains(where: { $0.event.keypointConfidence < configuration.minimumCriticalKeypointConfidence }) {
            return .lowKeypointConfidence
        }
        // §4.6.4 "or the foot is outside the central 70 % of the frame width".
        let margin = (1 - configuration.centralFrameWidthFraction) / 2 * imageWidth
        for entry in critical {
            guard frames.indices.contains(entry.event.frameIndex), let foot = frames[entry.event.frameIndex].position(entry.joint) else { continue }
            if foot.x < margin || foot.x > imageWidth - margin { return .outsideCentralFrame }
        }
        // §4.6.6: a critical frame that failed the bone-length check cannot be measured.
        if critical.contains(where: { rejectedFrames.contains($0.event.frameIndex) }) { return .boneLengthInconsistent }
        guard let contactTime = step.contactTime else { return .incompleteStance }
        if contactTime > configuration.maximumContactSeconds { return .implausibleTiming }
        if let stepTime = step.stepTime, stepTime < configuration.minimumStepSeconds || stepTime > configuration.maximumStepSeconds {
            return .implausibleTiming
        }
        if let strideTime = step.strideTime, strideTime < 2 * configuration.minimumStepSeconds || strideTime > 2 * configuration.maximumStepSeconds {
            return .implausibleTiming
        }
        return nil
    }
}
