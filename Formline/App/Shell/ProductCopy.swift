import Core

/// User-facing strings owned by the app shell. Every string here must pass `CopySafety` (contract A.11).
enum ProductCopy {
    static let name = "Formline"

    /// The product promise, verbatim from the spec.
    static let promise = "See how you run, know what's real, and watch it change."

    /// Shown while the app runs on generated data instead of the camera and Health.
    static let simulatedDataNotice = "Showing simulated data"

    /// Every string above. The app tests lint this list, so add new strings here as well.
    static let all = [name, promise, simulatedDataNotice]

    /// Labels of the banned copy patterns found in `text` (`CopySafety` from Core); empty when the text is fine.
    static func violations(in text: String) -> [String] {
        CopySafety.violations(in: text)
    }
}
