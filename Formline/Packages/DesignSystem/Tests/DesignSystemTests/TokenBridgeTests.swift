#if canImport(SwiftUI)
import SwiftUI
import XCTest
@testable import DesignSystem

/// The contrast tests judge the palette's sRGB values, so the colour SwiftUI is handed has to be exactly
/// that value, for the right appearance. These tests call the bridge directly; nothing is rendered.
@MainActor
final class TokenBridgeTests: XCTestCase {
    /// Half of one 8-bit step. Confusing gamma-encoded with linear components would miss by far more.
    private let tolerance = 0.002

    func testEveryTokenResolvesToItsPaletteValueInLightAndDark() {
        var environment = EnvironmentValues()
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            environment.colorScheme = scheme
            let variant = PaletteVariant(scheme)
            for token in ColorToken.allCases {
                let resolved = token.resolve(in: environment)
                let expected = token.value(for: variant)
                let name = "\(token.rawValue) in \(variant.rawValue)"
                XCTAssertEqual(Double(resolved.red), expected.red, accuracy: tolerance, name)
                XCTAssertEqual(Double(resolved.green), expected.green, accuracy: tolerance, name)
                XCTAssertEqual(Double(resolved.blue), expected.blue, accuracy: tolerance, name)
                XCTAssertEqual(Double(resolved.opacity), 1, accuracy: tolerance, name)
            }
        }
    }

    func testResolvedColorKeepsTheSRGBComponents() {
        let color = SRGBColor(hex: 0x0F55CC).resolvedColor
        XCTAssertEqual(Double(color.red), 15.0 / 255, accuracy: tolerance)
        XCTAssertEqual(Double(color.green), 85.0 / 255, accuracy: tolerance)
        XCTAssertEqual(Double(color.blue), 204.0 / 255, accuracy: tolerance)
        XCTAssertEqual(Double(color.opacity), 1, accuracy: tolerance)
    }
}
#endif
