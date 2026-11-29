import Core
import Foundation

/// Read access to the two aligned tracks: positions from the smoothed track, confidences from the raw one.
/// Frames rejected by GaitKit's bone-length check read as "no data".
struct PoseSeries: Sendable {
    private let smoothed: [PoseFrame]
    private let raw: [PoseFrame]
    private let rejected: Set<Int>
    let nominalFPS: Double

    init(smoothed: PoseTrack, raw: PoseTrack, rejectedFrameIndices: [Int]) {
        self.smoothed = smoothed.frames
        // The tracks are meant to align 1:1. If they do not, confidences fall back to the smoothed track rather
        // than being read from the wrong frame.
        self.raw = raw.frames.count == smoothed.frames.count ? raw.frames : smoothed.frames
        self.rejected = Set(rejectedFrameIndices)
        self.nominalFPS = smoothed.nominalFPS
    }

    var count: Int { smoothed.count }

    func isUsable(_ index: Int) -> Bool {
        index >= 0 && index < smoothed.count && !rejected.contains(index)
    }

    func timestamp(_ index: Int) -> TimeInterval? {
        index >= 0 && index < smoothed.count ? smoothed[index].timestamp : nil
    }

    /// Smoothed position; `nil` for a missing joint, a rejected frame or a non-finite coordinate.
    func position(_ joint: JointName, at index: Int) -> Vector2? {
        guard isUsable(index), let point = smoothed[index].position(joint), point.x.isFinite, point.y.isFinite else { return nil }
        return point
    }

    func hipMid(at index: Int) -> Vector2? {
        guard let left = position(.leftHip, at: index), let right = position(.rightHip, at: index) else { return nil }
        return (left + right) / 2
    }

    func shoulderMid(at index: Int) -> Vector2? {
        guard let left = position(.leftShoulder, at: index), let right = position(.rightShoulder, at: index) else { return nil }
        return (left + right) / 2
    }

    /// Detector confidence from the raw track; 0 for a missing joint or frame.
    func confidence(_ joint: JointName, at index: Int) -> Double {
        guard index >= 0, index < raw.count else { return 0 }
        return raw[index].confidence(joint)
    }

    /// Mean and minimum confidence of several joints in one frame.
    func confidence(of joints: [JointName], at index: Int) -> (mean: Double, minimum: Double) {
        guard !joints.isEmpty else { return (0, 0) }
        var sum = 0.0
        var lowest = Double.infinity
        for joint in joints {
            let value = confidence(joint, at: index)
            sum += value
            lowest = min(lowest, value)
        }
        return (sum / Double(joints.count), lowest)
    }

    /// Mean confidence of several joints over a range of frames (every frame counts equally).
    func meanConfidence(of joints: [JointName], frames: ClosedRange<Int>) -> Double? {
        let lower = max(0, frames.lowerBound)
        let upper = min(raw.count - 1, frames.upperBound)
        guard lower <= upper, !joints.isEmpty else { return nil }
        var sum = 0.0
        for index in lower...upper { sum += confidence(of: joints, at: index).mean }
        return sum / Double(upper - lower + 1)
    }
}
