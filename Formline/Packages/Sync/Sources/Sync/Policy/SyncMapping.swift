import Core

/// The single place that decides which kinds of record may leave the device.
///
/// App Store Guideline 5.1.3(ii): personal health information is never stored in iCloud.
/// - HealthKit-derived data is never synced; it is re-derived per device.
/// - The pain journal is device-only.
/// - Camera-derived sessions and videos sync only while flag `iCloudSessionSync` is on. It is off by default.
///
/// The mapping decides per kind of record (`RecordKind`), which is as fine as Core's vocabulary goes. It
/// cannot see inside a record, so it cannot hold back one field of a kind it allows. Until Core has a kind
/// for them, the [v1.1] engine must itself leave out free text the runner typed and anything read from
/// Apple Health when it builds what it sends; see `SyncPolicy.allowed`.
public enum SyncMapping {
    /// The one flag that can let anything sync. Off by default and reserved for v1.1, pending a legal check.
    public static let gatingFlag: FeatureFlag = .iCloudSessionSync

    /// The rule for a kind of record. No flag is read here.
    public static func rule(for kind: RecordKind) -> SyncRule {
        // Every case is named and there is no catch-all clause: a new `RecordKind` does not compile until
        // someone decides here whether it may ever leave the device.
        switch kind {
        case .driftReport, .watchMetricCache, .workoutShoeTag:
            .deviceOnly(.healthKitDerived)
        case .painEntry, .painPattern:
            .deviceOnly(.painJournal)
        case .runnerProfile:
            .deviceOnly(.bodyMeasurements)
        case .session, .sessionVideo, .poseTrack:
            flagGatedRule(isPersonalHealthInformation: kind.isPersonalHealthInformation)
        case .shoe, .preferences, .drillProgress:
            flagGatedRule(isPersonalHealthInformation: kind.isPersonalHealthInformation)
        }
    }

    /// Whether records of this kind may be synced under these flags.
    public static func policy(for kind: RecordKind, flags: FeatureFlags) -> SyncPolicy {
        rule(for: kind).policy(sessionSyncIsOn: flags.isEnabled(gatingFlag))
    }

    /// Every kind that may sync under these flags, in `RecordKind.allCases` order. Empty with default flags.
    public static func allowedKinds(flags: FeatureFlags) -> [RecordKind] {
        RecordKind.allCases.filter { policy(for: $0, flags: flags).isAllowed }
    }

    /// Every kind that never leaves the device whatever the flags say, in `RecordKind.allCases` order.
    public static var deviceOnlyKinds: [RecordKind] {
        RecordKind.allCases.filter { rule(for: $0).isDeviceOnly }
    }

    /// The rule for a kind listed above as flag-gated. Core's own classification has the last word: if Core
    /// calls the kind personal health information, it is device-only even though the list above says otherwise.
    static func flagGatedRule(isPersonalHealthInformation: Bool) -> SyncRule {
        isPersonalHealthInformation ? .deviceOnly(.personalHealthInformation) : .whenSessionSyncIsOn
    }
}
