import Foundation

/// Why `SyntheticRunner.generate()` could not produce a run. It never returns a broken pose instead.
public enum SyntheticRunnerError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The requested camera view has no synthetic model yet (the rear view arrives with the v1.1 pass).
    case viewNotImplemented
    /// The requested gait cannot be performed by a rigid two-link leg: the reason says which limit was hit.
    case infeasibleKinematics(String)
    /// A configuration value is outside its meaningful range (non-positive fps, probability outside 0…1, …).
    case invalidConfiguration(String)

    /// One plain sentence naming the problem.
    public var description: String {
        switch self {
        case .viewNotImplemented: "the synthetic runner only models the side view"
        case .infeasibleKinematics(let reason): "infeasible kinematics: \(reason)"
        case .invalidConfiguration(let reason): "invalid configuration: \(reason)"
        }
    }
}
