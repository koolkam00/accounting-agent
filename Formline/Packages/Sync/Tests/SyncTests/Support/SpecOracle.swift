import Core
import Foundation

/// The reviewer's second statement of spec §1 (App Store Guideline 5.1.3(ii)), written without looking at
/// `SyncMapping` or at the author's `ExpectedKinds`.
///
/// It is keyed by the names records are stored under, not by enum cases, so a kind that is renamed or given a
/// new meaning in Core shows up as a failing test here instead of silently following the code under test.
enum SpecOracle {
    /// `true`: may leave the device, and only while `iCloudSessionSync` is on. `false`: never, whatever the flags.
    static let mayLeaveTheDeviceWhileSessionSyncIsOn: [String: Bool] = [
        // "Camera-derived sessions and videos sync only if flag iCloudSessionSync is on."
        "session": true,
        "sessionVideo": true,
        "poseTrack": true,
        // What the runner chose that is not about their body (recorded assumption: same flag as sessions).
        "shoe": true,
        "preferences": true,
        "drillProgress": true,
        // Height and leg length (recorded assumption: body measurements stay on the device).
        "runnerProfile": false,
        // "HealthKit-derived data (Drift results, Watch metrics) is never synced."
        "driftReport": false,
        "watchMetricCache": false,
        "workoutShoeTag": false,
        // "The pain/injury journal is device-only."
        "painEntry": false,
        "painPattern": false,
    ]

    /// The stored name of the only flag that may let anything out.
    static let gatingFlagName = "iCloudSessionSync"

    /// What the spec says about `kind` under `flags`. `nil` when the table has no row for the kind.
    static func isAllowed(_ kind: RecordKind, under flags: FeatureFlags) -> Bool? {
        guard let mayLeave = mayLeaveTheDeviceWhileSessionSyncIsOn[kind.rawValue],
              let gatingFlag = FeatureFlag(rawValue: gatingFlagName) else { return nil }
        return mayLeave && flags.isEnabled(gatingFlag)
    }

    /// A snapshot in which every flag is, independently, left unset (so its default applies), on, or off.
    /// Unset is a state of its own: two flags default to on.
    static func randomFlags(using generator: inout SeededGenerator) -> FeatureFlags {
        var overrides: [FeatureFlag: Bool] = [:]
        for flag in FeatureFlag.allCases {
            switch Int.random(in: 0..<3, using: &generator) {
            case 0: overrides[flag] = true
            case 1: overrides[flag] = false
            default: break
            }
        }
        return FeatureFlags(overrides: overrides)
    }

    /// A list of changed records of random kinds, with repeats, as a store might hand it over.
    static func randomPending(using generator: inout SeededGenerator) -> [(kind: RecordKind, identifier: String)] {
        let kinds = RecordKind.allCases
        let count = Int.random(in: 0..<40, using: &generator)
        return (0..<count).map { index in
            (kind: kinds[Int.random(in: 0..<kinds.count, using: &generator)], identifier: "r\(index % 7)")
        }
    }

    /// One line naming a snapshot, for failure messages.
    static func describe(_ flags: FeatureFlags) -> String {
        flags.overrides.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    }
}
