import Core
import Foundation

/// Picks which detected person the live checks should look at.
///
/// The offline analysis tracks the runner properly (PoseKit). For the live gates a simpler rule is enough: the
/// person who appears tallest is the one closest to the camera, and that is who is setting up the shot.
enum RunnerCandidate {
    /// The person with the largest vertical extent of confident joints; `nil` when nobody has any.
    static func pick(from people: [PoseFrame], gravityDown: Vector2, minimumConfidence: Double) -> PoseFrame? {
        let down = gravityDown.length > 0 ? gravityDown.normalized : Vector2.imageDown
        var best: (pose: PoseFrame, extent: Double)?
        for person in people {
            let heights = person.joints.values.filter { $0.confidence >= minimumConfidence }.map { $0.position.dot(down) }
            guard let top = heights.min(), let bottom = heights.max() else { continue }
            let extent = bottom - top
            if best == nil || extent > (best?.extent ?? 0) { best = (person, extent) }
        }
        return best?.pose
    }

    /// Where the runner is across the picture: the hips when seen, otherwise the mean of the confident joints.
    static func horizontalPosition(of pose: PoseFrame, minimumConfidence: Double) -> Double? {
        if let hip = LensHeightEstimator.hipPoint(pose, minimumConfidence: minimumConfidence) { return hip.x }
        let xs = pose.joints.values.filter { $0.confidence >= minimumConfidence }.map(\.x)
        return Stats.mean(xs)
    }
}
