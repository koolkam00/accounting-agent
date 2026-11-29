import XCTest
@testable import DesignSystem

/// Spec §1: "WCAG 2.2 AA contrast". Contract C5: "WCAG AA contrast for token pairs".
final class ContrastTests: XCTestCase {
    private let tolerance = 1e-9

    func testRelativeLuminanceEndpoints() {
        XCTAssertEqual(SRGBColor(hex: 0x000000).relativeLuminance, 0, accuracy: tolerance)
        XCTAssertEqual(SRGBColor(hex: 0xFFFFFF).relativeLuminance, 1, accuracy: tolerance)
    }

    func testRelativeLuminanceUsesWCAGChannelWeights() {
        XCTAssertEqual(SRGBColor(hex: 0xFF0000).relativeLuminance, 0.2126, accuracy: tolerance)
        XCTAssertEqual(SRGBColor(hex: 0x00FF00).relativeLuminance, 0.7152, accuracy: tolerance)
        XCTAssertEqual(SRGBColor(hex: 0x0000FF).relativeLuminance, 0.0722, accuracy: tolerance)
    }

    func testRatioOfBlackOnWhiteIs21AndOfEqualColoursIs1() {
        let black = SRGBColor(hex: 0x000000)
        let white = SRGBColor(hex: 0xFFFFFF)
        XCTAssertEqual(Contrast.ratio(black, white), 21, accuracy: tolerance)
        XCTAssertEqual(Contrast.ratio(white, white), 1, accuracy: tolerance)
    }

    func testRatioDoesNotDependOnArgumentOrder() {
        let a = SRGBColor(hex: 0x0F55CC)
        let b = SRGBColor(hex: 0xF5F7FA)
        XCTAssertEqual(Contrast.ratio(a, b), Contrast.ratio(b, a), accuracy: tolerance)
    }

    /// Published reference points: #767676 is the lightest grey that passes 4.5:1 on white; #777777 just fails;
    /// #949494 is the lightest that passes 3:1.
    func testRatioMatchesKnownReferenceValues() {
        let white = SRGBColor(hex: 0xFFFFFF)
        XCTAssertEqual(Contrast.ratio(SRGBColor(hex: 0x767676), white), 4.54, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio(SRGBColor(hex: 0x777777), white), 4.48, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio(SRGBColor(hex: 0x949494), white), 3.03, accuracy: 0.01)
    }

    func testThresholdsAreTheAAValues() {
        XCTAssertEqual(ColorPairing.Usage.text.minimumRatio, 4.5)
        XCTAssertEqual(ColorPairing.Usage.nonText.minimumRatio, 3.0)
    }

    /// Text must reach 4.5:1 in BOTH light and dark.
    func testEveryDeclaredTextPairingMeets4Point5To1InLightAndDark() {
        let pairings = ColorPairing.all.filter { $0.usage == .text }
        XCTAssertFalse(pairings.isEmpty)
        for pairing in pairings {
            for variant in PaletteVariant.allCases {
                let ratio = pairing.ratio(in: variant)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(pairing) is \(ratio):1 in \(variant.rawValue)")
            }
        }
    }

    /// Non-text UI (icons, outlines, gauge parts) must reach 3:1 in BOTH light and dark.
    func testEveryDeclaredNonTextPairingMeets3To1InLightAndDark() {
        let pairings = ColorPairing.all.filter { $0.usage == .nonText }
        XCTAssertFalse(pairings.isEmpty)
        for pairing in pairings {
            for variant in PaletteVariant.allCases {
                let ratio = pairing.ratio(in: variant)
                XCTAssertGreaterThanOrEqual(ratio, 3.0, "\(pairing) is \(ratio):1 in \(variant.rawValue)")
            }
        }
    }

    func testPassesAgreesWithRatioAndThreshold() {
        for pairing in ColorPairing.all {
            for variant in PaletteVariant.allCases {
                XCTAssertEqual(pairing.passes(in: variant), pairing.ratio(in: variant) >= pairing.usage.minimumRatio)
            }
        }
        // A pairing that must fail: the two surfaces on each other.
        let weak = ColorPairing(.surface, on: .surfaceRaised, .nonText, component: "test")
        XCTAssertFalse(weak.passes(in: .light))
        XCTAssertFalse(weak.passes(in: .dark))
    }

    /// No token may exist without a declared, tested use.
    func testEveryTokenAppearsInADeclaredPairing() {
        let used = Set(ColorPairing.all.flatMap { [$0.foreground, $0.background] })
        for token in ColorToken.allCases {
            XCTAssertTrue(used.contains(token), "\(token.rawValue) is not covered by any declared pairing")
        }
    }

    /// Every status style's label, symbol and outline pairings are in the declared list.
    func testEveryStatusStyleIsCoveredByDeclaredPairings() {
        let declared = Set(ColorPairing.all.map { "\($0.foreground.rawValue)|\($0.background.rawValue)|\($0.usage.rawValue)" })
        for style in StatusStyle.all {
            XCTAssertTrue(declared.contains("\(style.foreground.rawValue)|\(style.background.rawValue)|text"), style.label)
            XCTAssertTrue(declared.contains("\(style.foreground.rawValue)|\(style.background.rawValue)|nonText"), style.label)
            for surface in ColorPairing.surfaces {
                XCTAssertTrue(declared.contains("\(style.foreground.rawValue)|\(surface.rawValue)|nonText"), style.label)
            }
        }
    }

    /// Every banner kind's pairings are in the declared list.
    func testEveryBannerKindIsCoveredByDeclaredPairings() {
        let declared = Set(ColorPairing.all.map { "\($0.foreground.rawValue)|\($0.background.rawValue)|\($0.usage.rawValue)" })
        for kind in BannerKind.allCases {
            XCTAssertTrue(declared.contains("textPrimary|\(kind.background.rawValue)|text"))
            XCTAssertTrue(declared.contains("\(kind.foreground.rawValue)|\(kind.background.rawValue)|nonText"))
        }
    }

    /// Text placed on a status container (e.g. a value inside a tinted row) stays readable too.
    func testPrimaryTextIsReadableOnEveryTintedBackground() {
        let backgrounds = ColorToken.allCases.filter { $0.rawValue.hasSuffix("Background") || $0 == .accentSubtle }
        XCTAssertFalse(backgrounds.isEmpty)
        for background in backgrounds {
            for variant in PaletteVariant.allCases {
                let ratio = Contrast.ratio(.textPrimary, background, in: variant)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "textPrimary on \(background.rawValue) is \(ratio):1 in \(variant.rawValue)")
            }
        }
    }
}
