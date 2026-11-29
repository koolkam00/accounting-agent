import Core
import Foundation

/// One measurement on a share card. Every line carries its confidence as text, never as colour alone.
public struct ShareCardMetricLine: Codable, Sendable, Equatable, Identifiable {
    public var metric: MetricID
    public var name: String
    public var valueText: String
    public var confidence: ConfidenceTier
    public var confidenceLabel: String

    public init(metric: MetricID, name: String, valueText: String, confidence: ConfidenceTier, confidenceLabel: String) {
        self.metric = metric
        self.name = name
        self.valueText = valueText
        self.confidence = confidence
        self.confidenceLabel = confidenceLabel
    }

    public var id: MetricID { metric }
    /// For VoiceOver, e.g. "Cadence, 172 spm, High confidence".
    public var accessibilityLabel: String { "\(name), \(valueText), \(confidenceLabel)" }
}

/// Everything on the image share card, as plain data. The app draws it; nothing here touches UIKit or SwiftUI.
public struct ShareCardContent: Codable, Sendable, Equatable {
    public static let maximumMetricLines = 4
    public static let defaultTitle = "My running form"
    public static let footerText = "Analysed on device with Formline"

    public var title: String
    /// When the clip was filmed. The app formats it for the runner's locale.
    public var date: Date
    /// At most four.
    public var metricLines: [ShareCardMetricLine]
    public var focusLine: String
    public var footer: String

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
