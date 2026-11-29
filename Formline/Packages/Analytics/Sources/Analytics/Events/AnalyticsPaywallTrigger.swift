/// Where the runner was when the paywall was shown: the Pro feature they asked for, or Settings.
///
/// This is the coarse, payload-free counterpart of the Entitlements package's paywall trigger (which carries
/// the tapped feature). It has a name of its own so that an app importing both packages never has two public
/// types with one name. The app maps one to the other; this package may depend on Core only.
///
/// There is deliberately no case for capture or for anything before the first result. The paywall never
/// appears there.
public enum AnalyticsPaywallTrigger: String, Sendable, Codable, CaseIterable, Hashable {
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
