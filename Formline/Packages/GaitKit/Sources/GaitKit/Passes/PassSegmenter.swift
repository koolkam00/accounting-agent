import Core
import Foundation

/// Splits a track into passes of the runner through the frame.
///
/// - Treadmill: exactly one pass (the whole track).
/// - Outdoor: a new pass starts where the runner was absent (a timestamp gap longer than
///   `GaitConfiguration.passGapSeconds`) or where the direction of travel reverses inside the frame.
struct PassSegmenter: Sendable {
    let configuration: GaitConfiguration

    /// Inclusive ranges of indices into `track.frames`, in time order.
    func spans(track: PoseTrack, environment: CaptureEnvironment, axes: GravityAxes) -> [ClosedRange<Int>] {
        let frames = track.frames
        guard !frames.isEmpty else { return [] }
        switch environment {
        case .treadmill:
            return [0...(frames.count - 1)]
        case .outdoor:
            var result: [ClosedRange<Int>] = []
            for stretch in stretchesWithoutGaps(frames) {
                for span in splitAtReversals(frames, span: stretch, axes: axes, imageWidth: track.imageSize.width) {
                    let duration = frames[span.upperBound].timestamp - frames[span.lowerBound].timestamp
                    if duration >= configuration.minimumPassSeconds { result.append(span) }
                }
            }
            return result
        }
    }

    private func stretchesWithoutGaps(_ frames: [PoseFrame]) -> [ClosedRange<Int>] {
        var result: [ClosedRange<Int>] = []
        var start = 0
        for index in 1..<max(1, frames.count) where frames[index].timestamp - frames[index - 1].timestamp > configuration.passGapSeconds {
            result.append(start...(index - 1))
            start = index
        }
        result.append(start...(frames.count - 1))
        return result
    }

    /// Zig-zag turning points of the hips' horizontal position: a reversal is confirmed once the hips have come
    /// back from their furthest point by more than the threshold, and the split is placed at that furthest point.
    private func splitAtReversals(_ frames: [PoseFrame], span: ClosedRange<Int>, axes: GravityAxes, imageWidth: Double) -> [ClosedRange<Int>] {
        let threshold = configuration.reversalTravelShareOfFrameWidth * imageWidth
        guard threshold > 0 else { return [span] }
        var result: [ClosedRange<Int>] = []
        var start = span.lowerBound
        var direction = 0.0
        var origin: Double?
        var extreme = (index: span.lowerBound, position: 0.0)
        for index in span {
            guard let hip = HipTravel.reference(in: frames[index], minimumConfidence: configuration.minimumSampleConfidence) else { continue }
            let position = axes.across(hip)
            guard let first = origin else {
                origin = position
                extreme = (index, position)
                continue
            }
            if direction == 0 {
                if abs(position - first) > threshold {
                    direction = position > first ? 1 : -1
                    extreme = (index, position)
                }
            } else if (position - extreme.position) * direction > 0 {
                extreme = (index, position)
            } else if (extreme.position - position) * direction > threshold, extreme.index < span.upperBound {
                result.append(start...extreme.index)
                start = extreme.index + 1
                direction = -direction
                extreme = (index, position)
            }
        }
        result.append(start...span.upperBound)
        return result
    }
}
