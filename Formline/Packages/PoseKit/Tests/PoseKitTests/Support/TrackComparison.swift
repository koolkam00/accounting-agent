import Core
import Foundation
@testable import PoseKit

/// Measurements of one pose track against another, joint by joint, for the smoothing tests.
/// `reference` is matched by video frame index, so it may contain frames the track does not have.
struct TrackComparison {
    let track: PoseTrack
    let reference: PoseTrack
    var joints: [JointName] = JointName.allCases

    private var referencePosition: [Int: Int] {
        Dictionary(uniqueKeysWithValues: reference.frames.enumerated().map { ($1.index, $0) })
    }

    /// Calls `body` with (track value, reference value) for every coordinate of every joint present in both.
    private func forEachCoordinate(_ body: (_ joint: JointName, _ axis: Int, _ value: Double, _ reference: Double) -> Void) {
        let lookup = referencePosition
        for frame in track.frames {
            guard let position = lookup[frame.index] else { continue }
            for joint in joints {
                guard let a = frame.joints[joint], let b = reference.frames[position].joints[joint] else { continue }
                body(joint, 0, a.x, b.x)
                body(joint, 1, a.y, b.y)
            }
        }
    }

    /// Root-mean-square coordinate difference, pixels.
    var rmsDifference: Double {
        var sum = 0.0
        var count = 0.0
        forEachCoordinate { _, _, value, reference in
            sum += (value - reference) * (value - reference)
            count += 1
        }
        return count > 0 ? (sum / count).squareRoot() : .nan
    }

    /// The largest |mean(track − reference)| over all joint coordinates, pixels.
    var largestMeanOffset: Double {
        var sums: [String: (total: Double, count: Double)] = [:]
        forEachCoordinate { joint, axis, value, reference in
            let key = "\(joint.rawValue).\(axis)"
            let entry = sums[key] ?? (0, 0)
            sums[key] = (entry.total + value - reference, entry.count + 1)
        }
        return sums.values.map { abs($0.total / $0.count) }.max() ?? .nan
    }

    /// How far the track trails the reference, in seconds (positive = late), pooled over all joint coordinates.
    ///
    /// For a small delay τ, `track(t) ≈ reference(t − τ) ≈ reference(t) − τ·reference′(t)`, so the least-squares
    /// delay is `τ = −Σ (track − reference)·reference′ / Σ reference′²`. The reference's velocity is its central
    /// difference over directly neighbouring frames.
    var lagSeconds: Double {
        let lookup = referencePosition
        var numerator = 0.0
        var denominator = 0.0
        for frame in track.frames {
            guard let position = lookup[frame.index], position > 0, position + 1 < reference.frames.count else { continue }
            let before = reference.frames[position - 1]
            let after = reference.frames[position + 1]
            guard before.index == frame.index - 1, after.index == frame.index + 1 else { continue }
            let span = after.timestamp - before.timestamp
            for joint in joints {
                guard let a = frame.joints[joint], let b = reference.frames[position].joints[joint],
                      let p = before.joints[joint], let n = after.joints[joint] else { continue }
                let velocityX = (n.x - p.x) / span
                let velocityY = (n.y - p.y) / span
                numerator += (a.x - b.x) * velocityX + (a.y - b.y) * velocityY
                denominator += velocityX * velocityX + velocityY * velocityY
            }
        }
        return denominator > 0 ? -numerator / denominator : .nan
    }
}

extension PoseTrack {
    /// The same track delayed by one frame: every frame shows the joints of the frame before it.
    var delayedByOneFrame: PoseTrack {
        var copy = self
        copy.frames = zip(frames.dropFirst(), frames).map { current, previous in
            PoseFrame(index: current.index, timestamp: current.timestamp, joints: previous.joints)
        }
        return copy
    }
}
