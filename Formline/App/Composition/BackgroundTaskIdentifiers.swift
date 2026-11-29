/// Identifiers for work that may continue after the app is sent to the background
/// (`BGContinuedProcessingTask`, iOS 26+, behind `FeatureFlag.continuedBackgroundProcessing`).
///
/// The system only accepts identifiers that are listed under `BGTaskSchedulerPermittedIdentifiers`
/// in Info.plist (generated from `project.yml`) and that start with the app's bundle identifier.
/// The Info.plist entry is the wildcard below; each analysis run registers and submits one concrete
/// identifier made with `analysisIdentifier(for:)`.
enum BackgroundTaskIdentifiers {
    /// Common prefix: the bundle identifier followed by the kind of work.
    static let analysisPrefix = "app.formline.ios.analysis"

    /// The value listed in Info.plist.
    static let analysisWildcard = analysisPrefix + ".*"

    /// A concrete identifier for one analysis run, e.g. the session's UUID string as the suffix.
    static func analysisIdentifier(for suffix: String) -> String {
        analysisPrefix + "." + suffix
    }
}
