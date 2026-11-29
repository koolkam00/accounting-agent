import Foundation

/// The two kinds of notice an `InfoBanner` can show. The kind is carried by the symbol's shape and by a
/// spoken prefix as well as by colour.
public enum BannerKind: String, Sendable, CaseIterable, Hashable {
    /// Neutral explanation, e.g. why something is not shown, or that video stays on the phone.
    case info
    /// Something the runner should read before acting (the pain banner, a refused clip).
    case caution

    /// A circle for information, a triangle for caution.
    public var symbol: String {
        switch self {
        case .info: IconName.info
        case .caution: IconName.caution
        }
    }

    /// Colour of the symbol and the outline.
    public var foreground: ColorToken {
        switch self {
        case .info: .info
        case .caution: .caution
        }
    }

    /// Tinted fill behind the text.
    public var background: ColorToken {
        switch self {
        case .info: .infoBackground
        case .caution: .cautionBackground
        }
    }

    /// Spoken before the banner's text so the kind does not depend on seeing the colour or the icon.
    public var spokenPrefix: String {
        switch self {
        case .info: "Note"
        case .caution: "Important"
        }
    }
}
