import Core
import Foundation

/// Spec §4.6.5: "The near leg is the one with the larger mean keypoint confidence and less occlusion."
///
/// Score per leg = mean confidence of hip, knee and ankle over the pass, counting a joint that was not detected
/// as confidence 0, so occlusion lowers the score directly. Only when the two scores are within the tie margin
/// does the geometric prior decide: travelling (or, on a treadmill, facing) image-right shows the runner's right
/// side to the camera.
struct NearSideSelector: Sendable {
    struct Choice: Sendable, Equatable {
        var side: BodySide
        var usedGeometricPrior: Bool
    }

    let tieMargin: Double

    static func legConfidence(_ side: BodySide, frames: [PoseFrame], span: ClosedRange<Int>) -> Double? {
        guard !span.isEmpty else { return nil }
        let joints: [JointName] = [.hip(side), .knee(side), .ankle(side)]
        var total = 0.0
        for index in span {
            for joint in joints { total += frames[index].confidence(joint) }
        }
        return total / Double(span.count * joints.count)
    }

    /// The side the confidences clearly favour, or `nil` for a near-tie.
    func confidentSide(frames: [PoseFrame], span: ClosedRange<Int>) -> BodySide? {
        guard let left = Self.legConfidence(.left, frames: frames, span: span),
              let right = Self.legConfidence(.right, frames: frames, span: span),
              abs(left - right) >= tieMargin else { return nil }
        return left > right ? .left : .right
    }

    static func geometricPrior(for direction: TravelDirection) -> BodySide {
        direction == .leftToRight ? .right : .left
    }

    func nearSide(frames: [PoseFrame], span: ClosedRange<Int>, direction: TravelDirection) -> Choice {
        if let side = confidentSide(frames: frames, span: span) { return Choice(side: side, usedGeometricPrior: false) }
        return Choice(side: Self.geometricPrior(for: direction), usedGeometricPrior: true)
    }
}
