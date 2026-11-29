/// User-facing strings owned by the app shell. Every string here must pass `CopySafety` (contract A.11).
enum ProductCopy {
    static let name = "Formline"

    /// The product promise, verbatim from the spec.
    static let promise = "See how you run, know what's real, and watch it change."

    /// Shown while the app runs on generated data instead of the camera and Health.
    static let simulatedDataNotice = "Showing simulated data"
}
