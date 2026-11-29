import XCTest
@testable import DesignSystem

final class ColorTokenTests: XCTestCase {
    func testHexRoundTrip() {
        for hex: UInt32 in [0x000000, 0xFFFFFF, 0x0F55CC, 0x123456, 0xABCDEF] {
            XCTAssertEqual(SRGBColor(hex: hex).hex, hex)
        }
        XCTAssertEqual(SRGBColor(hex: 0x0A6B60).hexString, "#0A6B60")
        XCTAssertEqual(SRGBColor(hex: 0x000001).hexString, "#000001")
        XCTAssertEqual(SRGBColor(hex: 0xFF12_3456).hex, 0x123456, "bits above the low 24 are ignored")
    }

    func testComponentsAreClampedToUnitRange() {
        let color = SRGBColor(red: -1, green: 2, blue: .nan)
        XCTAssertEqual(color.red, 0)
        XCTAssertEqual(color.green, 1)
        XCTAssertEqual(color.blue, 0)
    }

    func testMixedInterpolatesBetweenTheTwoColours() {
        let black = SRGBColor(hex: 0x000000)
        let white = SRGBColor(hex: 0xFFFFFF)
        XCTAssertEqual(black.mixed(with: white, amount: 0), black)
        XCTAssertEqual(black.mixed(with: white, amount: 1), white)
        XCTAssertEqual(black.mixed(with: white, amount: 0.5).red, 0.5, accuracy: 1e-12)
        XCTAssertEqual(black.mixed(with: white, amount: 7), white, "amount is clamped")
    }

    func testEveryTokenHasDistinctLightAndDarkValues() {
        for token in ColorToken.allCases {
            XCTAssertNotEqual(token.light, token.dark, "\(token.rawValue) has no dark variant of its own")
            XCTAssertEqual(token.value(for: .light), token.light)
            XCTAssertEqual(token.value(for: .dark), token.dark)
        }
    }

    func testSurfacesAreLightInLightAndDarkInDark() {
        for token in [ColorToken.surface, .surfaceRaised] {
            XCTAssertGreaterThan(token.light.relativeLuminance, 0.8)
            XCTAssertLessThan(token.dark.relativeLuminance, 0.05)
        }
    }

    /// The raised surface must read as raised: lighter than the screen in both appearances.
    func testRaisedSurfaceIsLighterThanTheScreen() {
        for variant in PaletteVariant.allCases {
            XCTAssertGreaterThan(ColorToken.surfaceRaised.value(for: variant).relativeLuminance,
                                 ColorToken.surface.value(for: variant).relativeLuminance)
        }
    }

    func testEveryStatusForegroundHasAMatchingBackgroundToken() {
        let names = Set(ColorToken.allCases.map(\.rawValue))
        let families = ["band", "confidence", "verdict", "evidence"]
        let foregrounds = ColorToken.allCases.filter { token in
            families.contains { token.rawValue.hasPrefix($0) } && !token.rawValue.hasSuffix("Background")
        }
        XCTAssertEqual(foregrounds.count, 4 + 4 + 3 + 3)
        for token in foregrounds {
            XCTAssertTrue(names.contains(token.rawValue + "Background"), "\(token.rawValue) has no background token")
        }
        XCTAssertTrue(names.contains("infoBackground"))
        XCTAssertTrue(names.contains("cautionBackground"))
    }

    /// "Not a traffic-light dashboard": no band-status colour is a saturated red, amber or green.
    /// Checked as hue: none falls in red (345°–20°), amber/yellow (35°–70°) or green (80°–160°) in either appearance.
    func testBandStatusColoursAvoidTrafficLightHues() {
        let tokens: [ColorToken] = [.bandTypical, .bandWatch, .bandOutside]
        for token in tokens {
            for variant in PaletteVariant.allCases {
                let hue = Self.hueDegrees(token.value(for: variant))
                let isRed = hue >= 345 || hue <= 20
                let isAmber = hue >= 35 && hue <= 70
                let isGreen = hue >= 80 && hue <= 160
                XCTAssertFalse(isRed || isAmber || isGreen, "\(token.rawValue) hue \(hue)° in \(variant.rawValue)")
            }
        }
    }

    private static func hueDegrees(_ color: SRGBColor) -> Double {
        let maxC = max(color.red, color.green, color.blue)
        let minC = min(color.red, color.green, color.blue)
        let delta = maxC - minC
        guard delta > 0 else { return 0 }
        var hue: Double
        if maxC == color.red {
            hue = ((color.green - color.blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxC == color.green {
            hue = (color.blue - color.red) / delta + 2
        } else {
            hue = (color.red - color.green) / delta + 4
        }
        hue *= 60
        return hue < 0 ? hue + 360 : hue
    }
}
