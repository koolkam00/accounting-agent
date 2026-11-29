import Core
import Foundation

/// Per-joint 1-€ smoothing of a recorded pose track (spec §4.6.1: "a per-joint 1-€ filter tuned per fps").
///
/// - Each joint's x and y are filtered separately with Core's `OneEuroFilter`, using
///   `OneEuroFilter.Parameters.recommended(fps:mode:)` for the track's frame-rate tier in the offline
///   forward–backward (`.zeroPhase`) mode, so the smoothed track does not lag the raw one.
/// - The tuning is in leg lengths, so it is scaled by the runner's leg length in pixels (median hip→knee +
///   knee→ankle), measured per pass.
/// - **Passes never mix.** A hole longer than the gap threshold starts a new pass: filters restart there and the
///   leg length is measured again, so a pass comes out exactly as if it were the only one in the clip.
///   The same threshold applies per joint: a joint that was missing for longer restarts on its own.
/// - Frame count, frame order, `index`, `timestamp`, the set of joints in every frame and every confidence are
///   preserved 1:1. Only x and y of joints that are present change. A joint that is absent stays absent.
/// - A pass in which no leg can be measured is returned unsmoothed: without the scale no tuning can be trusted.
///
/// Gait events must NOT be detected on this output (spec §4.6.1: events use unfiltered points); it is for angle
/// curves and overlays.
public struct PoseSmoother: Sendable {
    public struct Configuration: Sendable, Equatable {
        /// A hole between consecutive frames longer than this starts a new pass.
        /// `nil` (default) = `max(0.1 s, 3.5 frame intervals)`: one or two dropped frames never split a pass at any
        /// frame rate, while nobody can leave and re-enter the picture inside it.
        public var gapSeconds: TimeInterval?
        /// Hip, knee and ankle must be at least this confident to measure the leg length.
        public var legJointConfidence: Double

        public init(gapSeconds: TimeInterval? = nil, legJointConfidence: Double = PoseQuality.defaultMinimumConfidence) {
            self.gapSeconds = gapSeconds
            self.legJointConfidence = legJointConfidence
        }
    }

    public let configuration: Configuration

    public init() {
        self.init(configuration: Configuration())
    }

    public init(configuration: Configuration) {
        self.configuration = configuration
    }

    /// The hole, in seconds, that separates two passes for a clip of this frame rate.
    public func gapThreshold(fps: Double) -> TimeInterval {
        if let gap = configuration.gapSeconds, gap.isFinite, gap > 0 { return gap }
        guard fps.isFinite, fps > 0 else { return 0.1 }
        return max(0.1, 3.5 / fps)
    }

    /// Positions in `track.frames` of each pass: maximal runs of frames with no hole longer than the gap threshold.
    /// The ranges are in order and together cover every frame.
    public func passRanges(in track: PoseTrack) -> [Range<Int>] {
        let frames = track.frames
        guard !frames.isEmpty else { return [] }
        let gap = gapThreshold(fps: track.nominalFPS)
        var ranges: [Range<Int>] = []
        var start = 0
        for position in 1..<frames.count where frames[position].timestamp - frames[position - 1].timestamp > gap {
            ranges.append(start..<position)
            start = position
        }
        ranges.append(start..<frames.count)
        return ranges
    }

    /// A smoothed copy of `track`. See the type's documentation for what is and is not changed.
    public func smooth(_ track: PoseTrack) -> PoseTrack {
        var frames = track.frames
        let gap = gapThreshold(fps: track.nominalFPS)
        for range in passRanges(in: track) {
            guard let legLength = PoseQuality.legLengthPixels(in: Array(track.frames[range]),
                                                             minimumConfidence: configuration.legJointConfidence) else { continue }
            for joint in JointName.allCases {
                smooth(joint, in: range, of: &frames, gap: gap, fps: track.nominalFPS, legLengthPixels: legLength)
            }
        }
        var smoothed = track
        smoothed.frames = frames
        return smoothed
    }

    /// Filters one joint over one pass, restarting wherever the joint itself was missing for longer than `gap`.
    private func smooth(_ joint: JointName, in range: Range<Int>, of frames: inout [PoseFrame], gap: TimeInterval,
                        fps: Double, legLengthPixels: Double) {
        var run: [Int] = []
        for position in range where frames[position].joints[joint] != nil {
            if let previous = run.last, frames[position].timestamp - frames[previous].timestamp > gap {
                apply(joint, at: run, of: &frames, fps: fps, legLengthPixels: legLengthPixels)
                run.removeAll(keepingCapacity: true)
            }
            run.append(position)
        }
        apply(joint, at: run, of: &frames, fps: fps, legLengthPixels: legLengthPixels)
    }

    private func apply(_ joint: JointName, at positions: [Int], of frames: inout [PoseFrame], fps: Double, legLengthPixels: Double) {
        guard positions.count > 1 else { return }
        let timestamps: [TimeInterval] = positions.map { frames[$0].timestamp }
        let rawX: [Double] = positions.map { frames[$0].joints[joint]?.x ?? .nan }
        let rawY: [Double] = positions.map { frames[$0].joints[joint]?.y ?? .nan }
        let x = OneEuroFilter.smooth(rawX, timestamps: timestamps, fps: fps, signalUnitsPerLegLength: legLengthPixels, mode: .zeroPhase)
        let y = OneEuroFilter.smooth(rawY, timestamps: timestamps, fps: fps, signalUnitsPerLegLength: legLengthPixels, mode: .zeroPhase)
        for (offset, position) in positions.enumerated() {
            frames[position].joints[joint]?.x = x[offset]
            frames[position].joints[joint]?.y = y[offset]
        }
    }
}
