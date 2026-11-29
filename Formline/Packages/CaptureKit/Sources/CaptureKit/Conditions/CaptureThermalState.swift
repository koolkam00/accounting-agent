import Foundation

/// The phone's thermal state, mirroring `ProcessInfo.ThermalState` without importing it into pure code.
public enum CaptureThermalState: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
    case nominal
    case fair
    /// The system starts to reduce performance; high frame rates may drop frames.
    case serious
    /// The system is protecting itself; the camera may stop.
    case critical

    private var rank: Int {
        switch self {
        case .nominal: 0
        case .fair: 1
        case .serious: 2
        case .critical: 3
        }
    }

    public static func < (lhs: CaptureThermalState, rhs: CaptureThermalState) -> Bool { lhs.rank < rhs.rank }
}
