import Core

/// What the tracker measures about one detected person in one frame.
struct PersonMeasurement: Sendable {
    let pose: PoseFrame
    /// Box around the confident body joints.
    let bounds: PoseBounds
    /// Ankle position relative to the same-side hip, in body heights, for each side where both are confident.
    let limbOffsets: [(side: BodySide, offset: Vector2)]

    var center: Vector2 { bounds.center }
    /// Body height as the tracker understands it: the height of the box around the confident joints.
    var height: Double { bounds.height }

    /// `nil` when the detection has too few confident joints to count as a person, or no measurable height.
    init?(_ pose: PoseFrame, configuration: RunnerTracker.Configuration) {
        let floor = configuration.minimumJointConfidence
        let positions = PoseQuality.confidentPositions(in: pose, joints: JointName.visionJoints, minimumConfidence: floor)
        guard positions.count >= max(1, configuration.minimumConfidentJoints),
              let bounds = PoseBounds(enclosing: positions), bounds.height > 0 else { return nil }
        self.pose = pose
        self.bounds = bounds
        var offsets: [(side: BodySide, offset: Vector2)] = []
        for side in BodySide.allCases {
            let leg = PoseQuality.confidentPositions(in: pose, joints: [.hip(side), .ankle(side)], minimumConfidence: floor)
            guard leg.count == 2 else { continue }
            offsets.append((side, (leg[1] - leg[0]) / bounds.height))
        }
        limbOffsets = offsets
    }

    /// Order that does not depend on how the detector happened to list people: tallest first, then left to right,
    /// then top to bottom.
    static func canonicalOrder(_ a: PersonMeasurement, _ b: PersonMeasurement) -> Bool {
        if a.height != b.height { return a.height > b.height }
        if a.center.x != b.center.x { return a.center.x < b.center.x }
        return a.center.y < b.center.y
    }
}
