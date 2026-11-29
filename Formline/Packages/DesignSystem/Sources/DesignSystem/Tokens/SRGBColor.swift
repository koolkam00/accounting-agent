import Foundation

/// An opaque colour in the sRGB colour space. Components are gamma-encoded and clamped to 0…1.
///
/// Tokens are opaque on purpose: a contrast ratio is only well defined between two solid colours,
/// so every pairing the components use can be checked in a unit test.
public struct SRGBColor: Sendable, Equatable, Hashable, CustomStringConvertible {
    public let red: Double
    public let green: Double
    public let blue: Double

    /// Components outside 0…1 are clamped; NaN becomes 0.
    public init(red: Double, green: Double, blue: Double) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
    }

    /// Creates a colour from `0xRRGGBB`. Bits above the low 24 are ignored.
    public init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// The colour rounded to 8 bits per channel, as `0xRRGGBB`.
    public var hex: UInt32 {
        (Self.byte(red) << 16) | (Self.byte(green) << 8) | Self.byte(blue)
    }

    /// `#RRGGBB`, upper case.
    public var hexString: String {
        let digits = String(hex, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    public var description: String { hexString }

    /// WCAG 2.2 relative luminance: 0 for black, 1 for white.
    public var relativeLuminance: Double {
        0.2126 * Self.linearized(red) + 0.7152 * Self.linearized(green) + 0.0722 * Self.linearized(blue)
    }

    /// Straight-line mix in gamma-encoded sRGB, which is how a translucent overlay composites on screen.
    /// `amount` 0 returns `self`, 1 returns `other`.
    public func mixed(with other: SRGBColor, amount: Double) -> SRGBColor {
        let t = Self.clamp(amount)
        return SRGBColor(
            red: red + (other.red - red) * t,
            green: green + (other.green - green) * t,
            blue: blue + (other.blue - blue) * t
        )
    }

    private static func clamp(_ component: Double) -> Double {
        component.isNaN ? 0 : min(1, max(0, component))
    }

    private static func byte(_ component: Double) -> UInt32 {
        UInt32((component * 255).rounded())
    }

    /// sRGB transfer function, with the 0.04045 threshold used by WCAG 2.2.
    private static func linearized(_ component: Double) -> Double {
        component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }
}
