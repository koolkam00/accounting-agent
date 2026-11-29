import Foundation

/// User-facing names and one-line descriptions, for the paywall's "what Pro adds" and "always free" lists.
/// Linted in tests with `CopySafety` and `PaywallCopyRules`.
extension AppFeature {
    /// The feature's name as shown in the paywall's lists. No trailing full stop.
    public var displayName: String {
        switch self {
        case .capture: "Guided filming"
        case .analysis: "On-device analysis"
        case .cameraMetrics: "Every camera metric"
        case .focus: "Your Focus"
        case .confidence: "Confidence and smallest real change"
        case .fullHistory: "Full history"
        case .compareSessions: "Compare two sessions"
        case .focusDrills: "Drills for your Focus"
        case .shoes: "Shoes"
        case .shareCard: "Share card"
        case .exportData: "Export your data"
        case .deleteData: "Delete your data"
        case .formDrift: "Form Drift trends"
        case .raceReport: "Race reports"
        case .freshVsTired: "Fresh vs tired"
        case .fullDrillLibrary: "Full drill library"
        case .trainingPlans: "Plans"
        case .shareCardCustomisation: "Share card styles"
        case .shoeTest: "Shoe Test"
        case .painPatterns: "Patterns"
        case .pdfReport: "PDF report"
        case .coachMode: "Coach mode"
        }
    }

    /// One sentence saying what the feature does.
    public var summary: String {
        switch self {
        case .capture: "Film your run with live checks before you start."
        case .analysis: "Every clip is analysed on this iPhone, as often as you like."
        case .cameraMetrics: "Every measurement from your clips, next to what is typical for runners at your pace."
        case .focus: "The one or two things most worth working on."
        case .confidence: "How sure each number is, and whether a difference is a real change or within noise."
        case .fullHistory: "Every session you have filmed, with no limit."
        case .compareSessions: "See what changed between two sessions."
        case .focusDrills: "The drills that go with your current Focus."
        case .shoes: "Tag your shoes and track their distance."
        case .shareCard: "Share a picture of your result."
        case .exportData: "Save everything Formline holds about you to a file."
        case .deleteData: "Erase your sessions and videos whenever you choose."
        case .formDrift: "How your form changes across a run, from your Apple Watch data, next to your similar runs."
        case .raceReport: "For half marathons and longer: the kilometre where your form began to drift."
        case .freshVsTired: "Compare clips filmed fresh with clips filmed tired."
        case .fullDrillLibrary: "Browse every drill, not only the ones for your current Focus."
        case .trainingPlans: "A drill plan built from your Focus, with a date to film again."
        case .shareCardCustomisation: "Choose what your share card shows and how it looks."
        case .shoeTest: "Film the same run in two pairs and see which differences are real."
        case .painPatterns: "See how your pain journal lines up with your form over time."
        case .pdfReport: "A printable report of a session or a comparison."
        case .coachMode: "Review athletes' clips, add notes and follow their trends."
        }
    }
}
