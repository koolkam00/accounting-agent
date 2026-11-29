import Core
import Foundation

/// One measurement on a share card. Every line carries its confidence as text, never as colour alone.
public struct ShareCardMetricLine: Codable, Sendable, Equatable, Identifiable {
    /// The measurement shown.
    public var metric: MetricID
    /// User-facing name of the measurement.
    public var name: String
    /// The value with its unit, formatted like the results screen.
    public var valueText: String
    /// Medium or high: lower-confidence values stay off the card.
    public var confidence: ConfidenceTier
    /// The confidence tier in words, e.g. "High confidence".
    public var confidenceLabel: String

    /// Creates a line.
    public init(metric: MetricID, name: String, valueText: String, confidence: ConfidenceTier, confidenceLabel: String) {
        self.metric = metric
        self.name = name
        self.valueText = valueText
        self.confidence = confidence
        self.confidenceLabel = confidenceLabel
    }

    /// A measurement appears at most once on a card.
    public var id: MetricID { metric }
    /// For VoiceOver, e.g. "Cadence, 172 spm, High confidence".
    public var accessibilityLabel: String { "\(name), \(valueText), \(confidenceLabel)" }
}

/// Everything on the image share card, as plain data. The app draws it; nothing here touches UIKit or SwiftUI.
public struct ShareCardContent: Codable, Sendable, Equatable {
    /// A card never shows more than four measurements.
    public static let maximumMetricLines = 4
    /// Title used when the runner has not typed one.
    public static let defaultTitle = "My running form"
    /// The fixed footer: where the analysis happened.
    public static let footerText = "Analysed on device with Formline"

    /// The runner's title for the card.
    public var title: String
    /// When the clip was filmed. The app formats it for the runner's locale.
    public var date: Date
    /// At most four.
    public var metricLines: [ShareCardMetricLine]
    /// The Focus in one line, e.g. "Focus: Land closer to under your hips".
    public var focusLine: String
    /// Fixed text at the bottom of the card.
    public var footer: String

    /// Creates a card. Lines beyond `maximumMetricLines` are dropped.
    public init(title: String, date: Date, metricLines: [ShareCardMetricLine], focusLine: String, footer: String = ShareCardContent.footerText) {
        self.title = title
        self.date = date
        self.metricLines = Array(metricLines.prefix(Self.maximumMetricLines))
        self.focusLine = focusLine
        self.footer = footer
    }

    /// The fixed strings and formatted values on the card (the title may be the runner's own words).
    public var allStrings: [String] {
        [focusLine, footer] + metricLines.flatMap { [$0.name, $0.valueText, $0.confidenceLabel] }
    }
}
