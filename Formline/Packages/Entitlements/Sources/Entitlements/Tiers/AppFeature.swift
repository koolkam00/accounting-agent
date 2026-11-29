import Core
import Foundation

/// Every capability the app can ask the entitlement gate about.
///
/// The split is the "fair pricing" differentiator (spec §2.2.8: unlimited free core analysis and all history
/// free) as filled in by the architecture contract, section C7. The free cases are free FOREVER: nothing in this
/// package can lock them, whatever the tier and whatever the feature flags say.
public enum AppFeature: String, Codable, Sendable, CaseIterable, Hashable {
    // MARK: Free forever

    /// Guided filming, as many clips as the runner likes.
    case capture
    /// On-device analysis of every clip, with no limit.
    case analysis
    /// Every metric measured from a clip, with its bands, evidence and video review.
    case cameraMetrics
    /// The one or two priorities for a session.
    case focus
    /// Confidence tiers, reasons and the smallest real change for every number.
    case confidence
    /// Every past session, with no cap on count or age.
    case fullHistory
    /// Comparing two sessions, with real-change verdicts.
    case compareSessions
    /// The drills attached to the current Focus.
    case focusDrills
    /// Shoe tagging and mileage.
    case shoes
    /// The standard image share card.
    case shareCard
    /// Exporting everything the app holds.
    case exportData
    /// Deleting sessions, videos or everything.
    case deleteData

    // MARK: Pro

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

    // MARK: Pro, v1.1 (each behind its feature flag)

    /// Shoe Test: the same run filmed in two pairs (flag `shoeTest`).
    case shoeTest
    /// Patterns between the pain journal and form (flags `painJournal` and `painPatterns`).
    case painPatterns
    /// A printable PDF report (flag `pdfReport`).
    case pdfReport
    /// Coach mode beta (flag `coachMode`).
    case coachMode

    /// The tier a runner needs before this feature opens.
    public var requiredTier: Tier {
        switch self {
        case .capture, .analysis, .cameraMetrics, .focus, .confidence, .fullHistory, .compareSessions,
             .focusDrills, .shoes, .shareCard, .exportData, .deleteData:
            .free
        case .formDrift, .raceReport, .freshVsTired, .fullDrillLibrary, .trainingPlans, .shareCardCustomisation,
             .shoeTest, .painPatterns, .pdfReport, .coachMode:
            .pro
        }
    }

    /// The release this feature ships in.
    public var release: ReleaseStage {
        switch self {
        case .shoeTest, .painPatterns, .pdfReport, .coachMode: .v1_1
        default: .mvp
        }
    }

    /// Feature flags that must ALL be on before the feature exists in this build. Empty for MVP features.
    /// A feature whose flags are off is hidden, never offered for sale.
    public var requiredFlags: [FeatureFlag] {
        switch self {
        case .shoeTest: [.shoeTest]
        // Patterns are drawn from the pain journal, so they cannot exist without it.
        case .painPatterns: [.painJournal, .painPatterns]
        case .pdfReport: [.pdfReport]
        case .coachMode: [.coachMode]
        default: []
        }
    }

    /// Features that are free forever, in catalogue order.
    public static var freeFeatures: [AppFeature] { allCases.filter { $0.requiredTier == .free } }

    /// Features that need Formline Pro, in catalogue order.
    public static var proFeatures: [AppFeature] { allCases.filter { $0.requiredTier == .pro } }
}
