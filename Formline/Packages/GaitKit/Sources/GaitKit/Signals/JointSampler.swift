import Core
import Foundation

/// Reads one keypoint out of a stretch of frames as measurements for resampling. Frames rejected by the
/// bone-length check and keypoints below the sampling confidence are skipped: they are never used (§4.6.6).
struct JointSampler: Sendable {
    let frames: [PoseFrame]
    let span: ClosedRange<Int>
    let rejected: Set<Int>
    let minimumConfidence: Double

    func points(_ joint: JointName) -> [TimedPoint] {
        var result: [TimedPoint] = []
        result.reserveCapacity(span.count)
        for index in span where !rejected.contains(index) {
            guard let keypoint = frames[index].joints[joint], keypoint.confidence >= minimumConfidence,
                  keypoint.x.isFinite, keypoint.y.isFinite else { continue }
            result.append(TimedPoint(time: frames[index].timestamp, position: keypoint.position))
        }
        return result
    }

    func resampled(_ joint: JointName, onto timeline: PassTimeline, maximumGap: TimeInterval) -> ResampledPoints {
        ResampledPoints.resample(points(joint), onto: timeline, maximumGap: maximumGap)
    }
}
