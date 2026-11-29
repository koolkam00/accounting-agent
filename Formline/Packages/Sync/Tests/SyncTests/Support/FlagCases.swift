import Core

/// One named snapshot of the feature flags.
struct FlagCase {
    let name: String
    let flags: FeatureFlags
}

/// The flag snapshots the sync rules are checked under.
///
/// All 2^27 combinations are too many to enumerate, so the tests use every structured family below and, in
/// `SyncMappingFlagCombinationTests`, also prove that the mapping reads one flag only.
enum FlagCases {
    /// A snapshot with EVERY flag set explicitly: on for the flags named, off for all the others.
    static func explicit(on enabled: Set<FeatureFlag>) -> FeatureFlags {
        FeatureFlags(overrides: Dictionary(uniqueKeysWithValues: FeatureFlag.allCases.map { ($0, enabled.contains($0)) }))
    }

    static var allOff: FlagCase { FlagCase(name: "all off", flags: explicit(on: [])) }
    static var allOn: FlagCase { FlagCase(name: "all on", flags: explicit(on: Set(FeatureFlag.allCases))) }
    static var defaults: FlagCase { FlagCase(name: "defaults", flags: .defaults) }

    /// Each flag on by itself, every other flag explicitly off.
    static var eachSingleFlagOn: [FlagCase] {
        FeatureFlag.allCases.map { FlagCase(name: "only \($0.rawValue) on", flags: explicit(on: [$0])) }
    }

    /// Each flag turned on over the shipping defaults.
    static var eachSingleFlagOnOverDefaults: [FlagCase] {
        FeatureFlag.allCases.map { FlagCase(name: "defaults + \($0.rawValue)", flags: FeatureFlags.defaults.setting($0, to: true)) }
    }

    /// Every flag on except one.
    static var allButOneFlagOn: [FlagCase] {
        FeatureFlag.allCases.map { FlagCase(name: "all on except \($0.rawValue)", flags: explicit(on: Set(FeatureFlag.allCases).subtracting([$0]))) }
    }

    /// Every pair of flags on together, all others explicitly off.
    static var everyPairOfFlagsOn: [FlagCase] {
        let all = FeatureFlag.allCases
        var cases: [FlagCase] = []
        for first in all.indices {
            for second in all.indices where second > first {
                cases.append(FlagCase(name: "\(all[first].rawValue) + \(all[second].rawValue)", flags: explicit(on: [all[first], all[second]])))
            }
        }
        return cases
    }

    /// The set the task names: {each single flag on, all flags on, all off}.
    static var required: [FlagCase] { eachSingleFlagOn + [allOn, allOff] }

    /// Everything above.
    static var all: [FlagCase] {
        required + [defaults] + eachSingleFlagOnOverDefaults + allButOneFlagOn + everyPairOfFlagsOn
    }
}

/// The spec's rules, written out by hand and independently of the code under test.
enum ExpectedKinds {
    /// "HealthKit-derived data (Drift results, Watch metrics) is never synced."
    static let healthKitDerived: [RecordKind] = [.driftReport, .watchMetricCache, .workoutShoeTag]
    /// "The pain/injury journal is device-only."
    static let painJournal: [RecordKind] = [.painEntry, .painPattern]
    /// Height and leg length stay on the device.
    static let bodyMeasurements: [RecordKind] = [.runnerProfile]
    /// "Camera-derived sessions and videos sync only if flag iCloudSessionSync is on."
    static let camera: [RecordKind] = [.session, .sessionVideo, .poseTrack]
    /// Allowed only when `iCloudSessionSync` is on.
    static let otherFlagGated: [RecordKind] = [.shoe, .preferences, .drillProgress]

    static var deviceOnly: [RecordKind] { healthKitDerived + painJournal + bodyMeasurements }
    static var flagGated: [RecordKind] { camera + otherFlagGated }
    static var everything: [RecordKind] { deviceOnly + flagGated }
}
