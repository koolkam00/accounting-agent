/// Why a record stays on the device.
///
/// The first four reasons are permanent: no feature flag lifts them. Only the last one depends on a flag.
public enum SyncBlockReason: String, Codable, Sendable, CaseIterable, Hashable {
    /// Read from HealthKit or the Apple Watch, or attached to that data: Form Drift results, cached Watch
    /// metrics, the shoe tagged on a workout. Personal health information is never stored in iCloud
    /// (App Store Guideline 5.1.3(ii)); Drift results and Watch metrics are worked out again on each device.
    case healthKitDerived
    /// The pain journal and the patterns drawn from it. Device-only.
    case painJournal
    /// The runner's height and leg length. Body measurements stay on the device.
    case bodyMeasurements
    /// Core classifies the record as personal health information and `SyncMapping` has no more specific reason.
    /// This is the safety net: such a record is never left to depend on a flag.
    case personalHealthInformation
    /// The record may sync, but flag `iCloudSessionSync` is off. Off is the default.
    case iCloudSessionSyncOff

    /// True when no feature flag can lift the block.
    public var isPermanent: Bool {
        switch self {
        case .healthKitDerived, .painJournal, .bodyMeasurements, .personalHealthInformation: true
        case .iCloudSessionSyncOff: false
        }
    }
}
