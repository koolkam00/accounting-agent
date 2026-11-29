import Core
import Foundation

/// Generates a kinematically consistent running figure and its exact ground truth, so the whole pipeline can run
/// with no camera, no video file, no Watch and no FootPose model (contract B4).
///
/// The motion is a forward-kinematic 2D model with rigid segments: the pelvis moves at constant speed with a
/// smooth vertical oscillation, each planted foot is fixed to the ground (or to the belt on a treadmill), knees
/// follow from two-link inverse kinematics, and the swing is C1-continuous with the stance at both ends.
/// Generation is fully deterministic for a configuration: the only randomness is seeded detector noise.
///
/// ```swift
/// let run = try SyntheticRunner(config: .typical).generate()
/// let source = SyntheticFrameSource(run: run)          // feed the pipeline
/// let cadence = run.truth.values[.cadence]             // compare its answer
/// ```
public struct SyntheticRunner: Sendable {
    /// What to generate.
    public let config: SyntheticRunnerConfig

    /// A runner for a configuration (the default one is `.typical`). Nothing is computed until `generate()`.
    public init(config: SyntheticRunnerConfig = SyntheticRunnerConfig()) {
        self.config = config
    }

    /// `capturedAt` of every synthetic clip (2026-01-01 00:00:00 UTC), so runs are reproducible.
    public static let referenceCaptureDate = Date(timeIntervalSince1970: 1_767_225_600)

    /// - Throws: `SyntheticRunnerError.viewNotImplemented` for the rear view,
    ///   `.invalidConfiguration` for meaningless values, and `.infeasibleKinematics` when the requested gait
    ///   cannot be performed by a rigid leg (it never emits a broken pose instead).
    public func generate() throws -> SyntheticRun {
        try config.validate()
        return try Self.generator(for: config).generate()
    }

    /// One generator per camera view. The rear-view model plugs in here.
    private static func generator(for config: SyntheticRunnerConfig) throws -> any SyntheticViewGenerating {
        switch config.view {
        case .side:
            return SideViewGenerator(config: config)
        case .rear:
            throw SyntheticRunnerError.viewNotImplemented
        }
    }
}

/// A camera view's synthetic model: turns a validated configuration into a complete run.
protocol SyntheticViewGenerating: Sendable {
    func generate() throws -> SyntheticRun
}
