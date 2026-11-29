import Core
import Foundation

/// Spec §4.6.6: "Bone-length consistency: reject frames where thigh or shank length deviates by more than 12 %
/// from the track median." The median is taken per pass (a runner can pass at different distances) and per
/// segment (left thigh, left shank, right thigh, right shank).
struct BoneLengthChecker: Sendable {
    struct Report: Sendable, Equatable {
        /// Indices into `PoseTrack.frames`, ascending.
        var rejectedFrameIndices: [Int]
        /// Median thigh + median shank per side over the frames that passed, pixels.
        var legLengthPixels: [BodySide: Double]
    }

    let tolerance: Double
    let minimumSampleConfidence: Double

    private struct Segment {
        var proximal: JointName
        var distal: JointName
        var side: BodySide
        var isThigh: Bool
    }

    private static let segments: [Segment] = BodySide.allCases.flatMap { side in
        [Segment(proximal: .hip(side), distal: .knee(side), side: side, isThigh: true),
         Segment(proximal: .knee(side), distal: .ankle(side), side: side, isThigh: false)]
    }

    private func length(_ segment: Segment, in frame: PoseFrame) -> Double? {
        guard let a = frame.joints[segment.proximal], let b = frame.joints[segment.distal],
              a.confidence >= minimumSampleConfidence, b.confidence >= minimumSampleConfidence else { return nil }
        let value = a.position.distance(to: b.position)
        return value.isFinite && value > 0 ? value : nil
    }

    func check(frames: [PoseFrame], span: ClosedRange<Int>) -> Report {
        var rejected = Set<Int>()
        var lengthsPerSegment: [[(index: Int, length: Double)]] = []
        for segment in Self.segments {
            var lengths: [(index: Int, length: Double)] = []
            for index in span {
                if let value = length(segment, in: frames[index]) { lengths.append((index, value)) }
            }
            lengthsPerSegment.append(lengths)
            guard let median = Stats.median(lengths.map(\.length)), median > 0 else { continue }
            for entry in lengths where abs(entry.length - median) > tolerance * median {
                rejected.insert(entry.index)
            }
        }
        var legLength: [BodySide: Double] = [:]
        for side in BodySide.allCases {
            var total = 0.0
            var complete = true
            for (segment, lengths) in zip(Self.segments, lengthsPerSegment) where segment.side == side {
                let kept = lengths.filter { !rejected.contains($0.index) }.map(\.length)
                if let median = Stats.median(kept) { total += median } else { complete = false }
            }
            if complete, total > 0 { legLength[side] = total }
        }
        return Report(rejectedFrameIndices: rejected.sorted(), legLengthPixels: legLength)
    }
}
