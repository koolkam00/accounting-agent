import Core
import Foundation

/// Treadmill: reads the belt's velocity in the image off the feet themselves. While a foot is flat on the belt
/// its ankle is at its lowest and moves exactly with the belt, so the median horizontal velocity of each ankle's
/// lowest samples is the belt velocity — and its sign tells which way the runner faces (planted feet travel
/// backward).
struct PlantedFootObserver: Sendable {
    let configuration: GaitConfiguration

    /// Horizontal image velocity of the planted feet in pixels per second, positive towards image-right.
    /// `nil` when neither ankle gives a usable signal.
    func plantedVelocity(sampler: JointSampler, axes: GravityAxes, timeline: PassTimeline) -> Double? {
        let window = SmoothingWindow(configuration: configuration, dt: timeline.dt)
        var velocities: [Double] = []
        for side in BodySide.allCases {
            let ankle = sampler.resampled(.ankle(side), onto: timeline, maximumGap: configuration.maximumInterpolatedGapSeconds)
            var lowness: [Double] = []
            var speed: [Double] = []
            for run in ankle.isValid.trueRuns where window.canFilter(count: run.count) {
                let positions = ankle.positions[run]
                lowness.append(contentsOf: window.smoothed(positions.map { axes.lowness($0) }))
                speed.append(contentsOf: window.velocity(positions.map { axes.across($0) }))
            }
            let share = min(1, max(0.01, configuration.plantedFootSampleShare))
            guard let cutoff = Stats.quantile(lowness, 1 - share) else { continue }
            for (value, velocity) in zip(lowness, speed) where value >= cutoff { velocities.append(velocity) }
        }
        return Stats.median(velocities)
    }
}
