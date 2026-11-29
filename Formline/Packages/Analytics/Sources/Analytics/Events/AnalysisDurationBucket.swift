import Foundation

/// How long the device took to analyse a clip, in coarse steps. The exact time is never kept.
///
/// Each bucket includes its lower bound and excludes its upper bound.
public enum AnalysisDurationBucket: String, Sendable, Codable, CaseIterable, Hashable {
    /// Less than 5 s (also any time below zero).
    case under5Seconds = "under5s"
    /// 5 s up to, not including, 15 s.
    case from5To15Seconds = "5to15s"
    /// 15 s up to, not including, 30 s.
    case from15To30Seconds = "15to30s"
    /// 30 s up to, not including, 60 s.
    case from30To60Seconds = "30to60s"
    /// 60 s up to, not including, 120 s.
    case from60To120Seconds = "60to120s"
    /// 120 s or more (also a time that is not a number).
    case from120Seconds = "120sOrMore"

    /// Buckets an elapsed time in seconds. Times below zero count as the shortest bucket; a time that is not a
    /// number counts as the longest.
    public init(seconds: TimeInterval) {
        if seconds < 5 {
            self = .under5Seconds
        } else if seconds < 15 {
            self = .from5To15Seconds
        } else if seconds < 30 {
            self = .from15To30Seconds
        } else if seconds < 60 {
            self = .from30To60Seconds
        } else if seconds < 120 {
            self = .from60To120Seconds
        } else {
            self = .from120Seconds
        }
    }

    /// Buckets an elapsed `Duration`, e.g. the difference of two `ContinuousClock` instants.
    public init(duration: Duration) {
        let parts = duration.components
        self.init(seconds: Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
    }
}
