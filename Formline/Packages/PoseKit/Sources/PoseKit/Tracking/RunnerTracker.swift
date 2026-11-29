import Core
import Foundation

/// Picks the runner out of everyone a pose detector finds, and keeps following that person.
///
/// A pose detector returns every person in the picture. This type answers "which one is the runner?" — a
/// HEURISTIC, recorded as an assumption, not something the spec defines:
///
/// 1. **Who counts.** A detection is a person only with at least `minimumConfidentJoints` of Vision's 19 body
///    joints at `minimumJointConfidence` or better. Anything less is ignored.
/// 2. **Same person, next frame.** A detection continues a person when it is the nearest one to where that person
///    should be by now (last position + smoothed speed), within a radius that grows with the time since they were
///    last seen, and of a similar height. Holes up to `maximumGapSeconds` are bridged; after a longer one the next
///    detection is a new person. So frames with nobody are harmless, and a runner who leaves and comes back starts
///    a new pass.
/// 3. **Who the runner is.** People whose legs move (the ankle's position relative to the hip varies by more than
///    `minimumLimbSpread` body heights) outrank people who stand still, however large the bystander is in the
///    picture. Among those, the largest wins. If nobody moves, the largest person wins.
///
/// There are two ways to use it:
/// - `runnerFrames(in:configuration:)` — a whole recorded clip. The decision is made once, with hindsight, so the
///   result never contains a bystander's frames from before the runner showed up. Analysis uses this.
/// - `update(people:timestamp:)` — live, one frame at a time, for capture gates. It answers with what it knows so
///   far: the largest person until someone's legs are seen moving, then that person for as long as they stay.
///   Use `Configuration.standingCalibration` while the runner is meant to stand still.
///
/// Known limits: two people of similar size who both move (another runner, a close passer-by) cannot be told
/// apart; whole clips take the one who was largest for longest, live tracking stays with whoever it followed
/// first. A person who is clearly LARGER than the runner and whose legs move for a good part of the clip (someone
/// walking past close to the camera, a bystander who stands and then walks off) is taken for the runner.
/// People are told apart by position and size only, not by appearance.
public struct RunnerTracker: Sendable {
    /// Everyone the pose detector found in one video frame.
    public struct Observation: Sendable, Equatable {
        /// Seconds from clip start. Observations must be fed in ascending time order; others are ignored.
        public var timestamp: TimeInterval
        /// Possibly empty.
        public var people: [PoseFrame]

        public init(timestamp: TimeInterval, people: [PoseFrame]) {
            self.timestamp = timestamp
            self.people = people
        }
    }

    public let configuration: Configuration
    private var associator: TrackletAssociator
    private var followedID: Int?
    private var hasFollowedMovingPerson = false

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
        associator = TrackletAssociator(configuration: configuration, retainsRetired: false)
    }

    /// `true` while a person is being followed (they may be missing from the current frame for a moment).
    public var isFollowing: Bool { followedID != nil }

    /// Forgets everyone. The next `update` starts from scratch.
    public mutating func reset() {
        self = RunnerTracker(configuration: configuration)
    }

    // MARK: Live

    /// Feeds one frame's detections and returns the runner's pose in this frame, or `nil` when the runner is not in
    /// it (nobody there, only people who do not count, the followed person briefly missing, or a frame whose
    /// timestamp is not later than the previous one).
    ///
    /// The followed person is kept for as long as they are in view. Two things can change who is followed:
    /// they stay away for more than `maximumGapSeconds`, or (with `prefersMovingPerson`) someone else's legs are
    /// moving while the followed person is known to be standing still or is clearly smaller (under
    /// `minimumPassHeightRatio` of the other's height). When nobody is followed, the largest person in the frame
    /// is taken — except that, once a moving person has been followed, people known to be standing still are
    /// never picked up: a bystander does not become "the runner" when the runner leaves.
    public mutating func update(people: [PoseFrame], timestamp: TimeInterval) -> PoseFrame? {
        guard let assignments = associator.ingest(people, at: timestamp) else { return nil }
        let alive = associator.active
        let prefersMoving = configuration.prefersMovingPerson

        if let id = followedID, let followed = alive.first(where: { $0.id == id }) {
            // Continuity first: the followed person is given up only for someone whose legs are moving, and only
            // when the followed person is known to be standing still or is clearly the smaller of the two.
            if prefersMoving, let mover = Self.largest(alive.filter { $0.recentMovement(configuration) == .moving }), mover.id != id {
                let isStill = followed.recentMovement(configuration) == .still
                let isClearlySmaller = followed.height < configuration.minimumPassHeightRatio * mover.height
                if isStill || isClearlySmaller { followedID = mover.id }
            }
        } else {
            // Nobody is followed: take the largest person in this frame. People known to be standing still are
            // passed over when someone is moving now, or once a moving person has been followed.
            let seenNow = Set(assignments.map(\.trackletID))
            var candidates = alive.filter { seenNow.contains($0.id) }
            if prefersMoving, hasFollowedMovingPerson || candidates.contains(where: { $0.recentMovement(configuration) == .moving }) {
                candidates.removeAll { $0.recentMovement(configuration) == .still }
            }
            followedID = Self.largest(candidates)?.id
        }

        if let id = followedID, let followed = associator.active.first(where: { $0.id == id }),
           followed.recentMovement(configuration) == .moving {
            hasFollowedMovingPerson = true
        }
        return assignments.first { $0.trackletID == followedID }?.measurement.pose
    }

    /// Tallest first; ties go to the person followed for longer (lower id).
    private static func largest(_ tracklets: [Tracklet]) -> Tracklet? {
        tracklets.min { a, b in
            if a.height != b.height { return a.height > b.height }
            return a.id < b.id
        }
    }

    // MARK: Whole clip

    /// The runner's frames for a whole clip, in time order: the poses of the chosen person exactly as they were
    /// passed in (joints, index and timestamp untouched). Frames without the runner are left out.
    ///
    /// Rule: follow everyone through the clip; if anyone's legs moved, only those people are considered
    /// (`prefersMovingPerson`). Among people of similar size the main pass is the one who was largest for longest
    /// (height × time in view); a clearly larger person (the other under `minimumPassHeightRatio` of their height)
    /// takes precedence however long the smaller one was in view, as long as their own passes add up to
    /// `minimumLargerPersonTimeShare` of the smaller one's time. Every other stretch that does not overlap the
    /// main pass in time, shows a person of similar height (`minimumPassHeightRatio`) and lasts at least
    /// `minimumAdditionalPassSeconds` is a further pass.
    public static func runnerFrames(in observations: [Observation], configuration: Configuration = Configuration()) -> [PoseFrame] {
        var associator = TrackletAssociator(configuration: configuration, retainsRetired: true)
        var followed: [(trackletID: Int, pose: PoseFrame)] = []
        for observation in observations {
            guard let assignments = associator.ingest(observation.people, at: observation.timestamp) else { continue }
            for assignment in assignments {
                followed.append((assignment.trackletID, assignment.measurement.pose))
            }
        }
        let runnerIDs = RunnerSelection.runnerTrackletIDs(among: associator.allTracklets, configuration: configuration)
        // `followed` is in observation order and the kept stretches do not overlap, so the result is in time order.
        return followed.filter { runnerIDs.contains($0.trackletID) }.map(\.pose)
    }

    /// `true` when a detection has enough confident joints to be considered a person by this configuration.
    public static func isPerson(_ pose: PoseFrame, configuration: Configuration = Configuration()) -> Bool {
        PersonMeasurement(pose, configuration: configuration) != nil
    }
}
