/// Where the runner was when the paywall was shown: the Pro feature they asked for, or Settings.
///
/// There is deliberately no case for capture or for anything before the first result. The paywall never
/// appears there.
public enum PaywallTrigger: String, Sendable, Codable, CaseIterable, Hashable {
    /// Form Drift trends across runs.
    case formDrift
    /// A race report.
    case raceReport
    /// Fresh-vs-Tired.
    case freshVsTired
    /// A drill outside the ones that come with the Focus.
    case drillLibrary
    /// A training plan.
    case trainingPlan
    /// Share-card customisation.
    case shareCardCustomisation
    /// The upgrade row in Settings.
    case settings
    /// Any other place. Add a case here before relying on this one.
    case other
}
