import Foundation

/// Fixed notices that must read the same everywhere they appear.
public enum BannerCopy {
    /// Shown wherever pain data is shown (contract C2, standing in for spec §6.12).
    public static let pain = "Formline describes how you move. It can't tell you why something hurts. "
        + "If pain is new, sharp, or not settling, see a physiotherapist or doctor."

    /// Composes what VoiceOver reads for a banner: kind, optional title, then the message.
    public static func accessibilityLabel(kind: BannerKind, title: String?, message: String) -> String {
        var parts = [kind.spokenPrefix]
        if let title, !title.isEmpty { parts.append(title) }
        parts.append(message)
        return Sentences.join(parts)
    }
}
