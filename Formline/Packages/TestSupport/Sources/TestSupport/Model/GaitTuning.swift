import Foundation

/// Internal shape constants of the gait model. They are not configuration: they only decide HOW the requested
/// targets are reached (how fast the foot rolls flat, when the heel lifts, how the swing leg folds).
struct GaitTuning: Sendable, Equatable {
    /// Knee flexion velocity the landing rocker is solved for (rad/s). ≈ 300°/s, as measured in distance runners.
    var kneeFlexionVelocityAtContact = 300.0 * Double.pi / 180
    /// The landing rocker (heel-first: heel → flat; toe-first: toe → flat) lasts between these bounds.
    var minimumRockerTime = 0.012
    var maximumRockerShareOfStance = 0.30
    /// The heel lifts once the flat-foot knee is extending faster than this (rad/s), or at the latest share of stance.
    var heelOffExtensionRate = 250.0 * Double.pi / 180
    var latestHeelOffShareOfStance = 0.88
    /// Knee flexion and flexion velocity at toe-off (rad, rad/s). The flexion is reduced automatically when the
    /// contact length needs a straighter leg.
    var toeOffKneeFlexion = 22.0 * Double.pi / 180
    var toeOffKneeFlexionVelocity = 120.0 * Double.pi / 180
    /// At toe-off the leg + foot chain uses at most this share of its full reach (a chain closer to straight
    /// would need an ankle plantarflexed far beyond what a runner's ankle does), and the knee keeps at least
    /// `minimumToeOffKneeFlexion`.
    var toeOffReachUse = 0.965
    var minimumToeOffKneeFlexion = 8.0 * Double.pi / 180
    /// The stance leg never gets closer to dead straight than this share of thigh + shank.
    var reachLimitShare = 0.9998
    /// Allowed range of the pelvis warp when steering peak stance knee flexion.
    var warpRange: ClosedRange<Double> = -0.5...0.75
    /// Swing: nominal duration of the short parabolic run-in to an end state.
    var swingBufferTime = 0.045
    /// Swing ankle: dorsiflexed by this share of the swing, to at least `minimumSwingDorsiflexion` and at least
    /// `swingDorsiflexionMargin` beyond the landing attitude (radians).
    var dorsiflexedByShare = 0.55
    var swingDorsiflexionMargin = 0.12
    var minimumSwingDorsiflexion = 0.08
    /// Swing shapes tried in order until the foot clears the ground (see `SwingModel.makeClearing`).
    var swingShapes: [SwingModel.Shape] = [
        .init(foldShare: 0.45, trailTime: 0.12),
        .init(foldShare: 0.40, trailTime: 0.16),
        .init(foldShare: 0.36, trailTime: 0.20),
        .init(foldShare: 0.32, trailTime: 0.24),
    ]
    /// Tolerance for the swing foot dipping below the ground plane, metres.
    var clearanceTolerance = 0.0005

    func swingKneeFlexion(speed: Double) -> Double {
        let degrees = min(125, max(70, 60 + 11 * speed))
        return degrees * Double.pi / 180
    }

    static let standard = GaitTuning()
}
