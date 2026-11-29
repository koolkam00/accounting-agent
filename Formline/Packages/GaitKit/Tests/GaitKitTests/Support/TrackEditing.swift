import Core
import Foundation

/// Small edits of a pose track, for constructing inputs that trigger one rule at a time.
extension PoseTrack {
    /// Applies `edit` to one frame.
    func editingFrame(_ index: Int, _ edit: (inout PoseFrame) -> Void) -> PoseTrack {
        var copy = self
        edit(&copy.frames[index])
        return copy
    }

    /// Moves every keypoint by the same offset.
    func translated(by offset: Vector2) -> PoseTrack {
        var copy = self
        for index in copy.frames.indices {
            for (joint, keypoint) in copy.frames[index].joints {
                copy.frames[index].joints[joint] = Keypoint(x: keypoint.x + offset.x, y: keypoint.y + offset.y, confidence: keypoint.confidence)
            }
        }
        return copy
    }

    /// The same poses played `factor` times slower (timestamps stretched, nominal rate lowered).
    func slowedDown(by factor: Double) -> PoseTrack {
        var copy = self
        for index in copy.frames.indices { copy.frames[index].timestamp *= factor }
        copy.nominalFPS /= factor
        return copy
    }

    /// Only the frames up to and including `time`.
    func truncated(after time: TimeInterval) -> PoseTrack {
        var copy = self
        copy.frames = frames.filter { $0.timestamp <= time }
        return copy
    }

    /// Without the six FootPose joints.
    func strippingFootKeypoints() -> PoseTrack {
        var copy = self
        for index in copy.frames.indices {
            for joint in JointName.footJoints { copy.frames[index].joints[joint] = nil }
        }
        copy.hasFootKeypoints = false
        return copy
    }
}
