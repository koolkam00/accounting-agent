import Core
import Foundation

/// The capabilities that need Formline Pro, and nothing else (architecture contract C7: "Pro: Form Drift trends
/// + race reports + Fresh-vs-Tired, the full drill library and plans, share-card customisation, and (v1.1) Shoe
/// Test, Patterns, PDF, Coach mode").
///
/// `AppFeature` is the full catalogue the gate answers questions about, free features included. `ProFeature` is
/// its Pro subset as a type of its own, so code that means "something we sell" cannot name a free feature:
/// `ProFeature.allCases` is exactly what the paywall may ever list. Every case has the same raw value as its
/// `AppFeature` counterpart; convert with `feature` and `AppFeature.proFeature`.
///
/// Ask the gate with the `AppFeature`: `EntitlementGate.access(to: ProFeature.formDrift.feature, …)`.
public enum ProFeature: String, Codable, Sendable, CaseIterable, Hashable {
    /// Form Drift trends from Apple Watch data.
    case formDrift
    /// Race reports for workouts of 21.1 km or more.
    case raceReport
    /// Fresh-vs-Tired comparisons.
    case freshVsTired
    /// Browsing every drill, beyond the ones attached to the Focus.
    case fullDrillLibrary
    /// Drill plans generated from the Focus.
    case trainingPlans
    /// Choosing what the share card shows and how it looks.
    case shareCardCustomisation
    /// Shoe Test (v1.1, flag `shoeTest`).
    case shoeTest
    /// Patterns between the pain journal and form (v1.1, flags `painJournal` and `painPatterns`).
    case painPatterns
    /// PDF report (v1.1, flag `pdfReport`).
    case pdfReport
    /// Coach mode (v1.1, flag `coachMode`).
    case coachMode

    /// `nil` when `feature` is free.
    public init?(_ feature: AppFeature) {
        self.init(rawValue: feature.rawValue)
    }

    /// The same capability in the full catalogue. Its `requiredTier` is always `.pro`.
    public var feature: AppFeature {
        switch self {
        case .formDrift: .formDrift
        case .raceReport: .raceReport
        case .freshVsTired: .freshVsTired
        case .fullDrillLibrary: .fullDrillLibrary
        case .trainingPlans: .trainingPlans
        case .shareCardCustomisation: .shareCardCustomisation
        case .shoeTest: .shoeTest
        case .painPatterns: .painPatterns
        case .pdfReport: .pdfReport
        case .coachMode: .coachMode
        }
    }

    /// The release this feature ships in.
    public var release: ReleaseStage { feature.release }

    /// Feature flags that must all be on before the feature exists in this build.
    public var requiredFlags: [FeatureFlag] { feature.requiredFlags }

    /// The name shown in the paywall's "What Pro adds" list.
    public var displayName: String { feature.displayName }

    /// One sentence saying what the feature does.
    public var summary: String { feature.summary }
}

extension AppFeature {
    /// This feature as a `ProFeature`; `nil` when it is free.
    public var proFeature: ProFeature? { ProFeature(self) }
}
