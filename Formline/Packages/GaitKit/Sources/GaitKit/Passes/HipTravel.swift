import Core
import Foundation

/// Where the hips are and how fast they travel across the image.
enum HipTravel {
    /// hipMid when both hips were detected; otherwise the root joint; otherwise whichever hip there is.
    static func reference(in frame: PoseFrame, minimumConfidence: Double) -> Vector2? {
        func usable(_ joint: JointName) -> Vector2? {
            guard let keypoint = frame.joints[joint], keypoint.confidence >= minimumConfidence else { return nil }
            return keypoint.position
        }
        if let left = usable(.leftHip), let right = usable(.rightHip) { return (left + right) / 2 }
        return usable(.root) ?? usable(.leftHip) ?? usable(.rightHip)
    }

    /// Horizontal hip velocity over a stretch of frames in pixels per second, positive towards image-right:
    /// the slope of a robust (Huber) line through hip position against time, so a few bad detections do not
    /// tilt it. Falls back to least squares, then to (last − first) ÷ time.
    static func horizontalVelocity(frames: [PoseFrame], span: ClosedRange<Int>, excluding rejected: Set<Int>,
                                   axes: GravityAxes, minimumConfidence: Double) -> Double? {
        var rows: [[Double]] = []
        var positions: [Double] = []
        guard let origin = frames[span].first?.timestamp else { return nil }
        for index in span where !rejected.contains(index) {
            guard let hip = reference(in: frames[index], minimumConfidence: minimumConfidence) else { continue }
            rows.append([1, frames[index].timestamp - origin])
            positions.append(axes.across(hip))
        }
        guard rows.count >= 3, let first = rows.first, let last = rows.last, last[1] > first[1] else { return nil }
        if let fit = Regression.huber(x: rows, y: positions), fit.coefficients.count == 2, fit.coefficients[1].isFinite {
            return fit.coefficients[1]
        }
        if let line = Regression.ordinaryLeastSquares(x: rows, y: positions), line.count == 2, line[1].isFinite {
            return line[1]
        }
        return (positions[positions.count - 1] - positions[0]) / (last[1] - first[1])
    }
}
