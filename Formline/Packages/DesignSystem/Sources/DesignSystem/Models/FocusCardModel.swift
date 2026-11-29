import Core
import Foundation

/// The content of a `FocusCard`: one of the session's one or two priorities (§4.8). It deliberately carries
/// no number for how a Focus was ranked; the ranking is never shown.
public struct FocusCardModel: Sendable, Equatable {
    /// Small heading above the title.
    public var eyebrow: String
    /// What to work on, e.g. the metric's display name.
    public var title: String
    /// One or two plain sentences.
    public var message: String
    public var status: BandStatus?
    public var bandSource: BandSource
    public var confidence: ConfidenceTier?

    /// The heading used unless another is given.
    public static let defaultEyebrow = "Your Focus"

    /// - Parameter status: Shown as a chip; `nil` or `.notMeasured` shows none.
    public init(eyebrow: String = FocusCardModel.defaultEyebrow, title: String, message: String,
                status: BandStatus? = nil, bandSource: BandSource = .population, confidence: ConfidenceTier? = nil) {
        self.eyebrow = eyebrow
        self.title = title
        self.message = message
        self.status = status
        self.bandSource = bandSource
        self.confidence = confidence
    }

    /// Style of the status chip, if there is a status to show.
    public var statusStyle: StatusStyle? {
        guard let status, status != .notMeasured else { return nil }
        return .band(status, source: bandSource)
    }

    /// True when the card has a status chip or a confidence badge to show.
    public var hasBadges: Bool {
        statusStyle != nil || confidence != nil
    }

    /// Heading VoiceOver reads for the card: "Your Focus: Foot landing distance".
    public var accessibilityLabel: String {
        eyebrow.isEmpty ? title : "\(eyebrow): \(title)"
    }

    /// The rest of the card as sentences: status, confidence, then the message.
    public var accessibilityValue: String {
        var parts: [String] = []
        if let statusStyle { parts.append(statusStyle.accessibilityLabel) }
        if let confidence { parts.append(StatusStyle.confidence(confidence).accessibilityLabel) }
        parts.append(message)
        return Sentences.join(parts)
    }
}
