import XCTest
@testable import DesignSystem

final class TokenScaleTests: XCTestCase {
    func testSpacingScaleIsPositiveAndStrictlyAscending() {
        XCTAssertEqual(Spacing.scale.count, 8)
        XCTAssertTrue(Spacing.scale.allSatisfy { $0 > 0 })
        XCTAssertEqual(Spacing.scale, Spacing.scale.sorted())
        XCTAssertEqual(Set(Spacing.scale).count, Spacing.scale.count)
    }

    func testRadiusScaleIsPositiveAndStrictlyAscending() {
        XCTAssertTrue(Radius.scale.allSatisfy { $0 > 0 })
        XCTAssertEqual(Radius.scale, Radius.scale.sorted())
        XCTAssertEqual(Set(Radius.scale).count, Radius.scale.count)
    }

    /// Buttons: "minimum 44×44 pt targets".
    func testMinimumTapTargetIs44Points() {
        XCTAssertEqual(Sizing.minimumTapTarget, 44)
    }

    func testOutlinesAreAtLeastOnePoint() {
        XCTAssertGreaterThanOrEqual(Sizing.outlineWidth, 1)
        XCTAssertGreaterThanOrEqual(Sizing.strongOutlineWidth, Sizing.outlineWidth)
        XCTAssertGreaterThan(Sizing.gaugeMarkerWidth, 0)
        XCTAssertGreaterThan(Sizing.gaugeTrackHeight, Sizing.gaugeMarkerWidth)
    }

    func testIconNamesAreWellFormedSFSymbolNames() {
        XCTAssertFalse(IconName.all.isEmpty)
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789.")
        for name in IconName.all {
            XCTAssertFalse(name.isEmpty)
            XCTAssertTrue(name.allSatisfy { allowed.contains($0) }, name)
            XCTAssertFalse(name.hasPrefix("."), name)
            XCTAssertFalse(name.hasSuffix("."), name)
            XCTAssertFalse(name.contains(".."), name)
        }
    }

    /// Every text role is a Dynamic Type text style (no fixed sizes), and none is the smallest style.
    func testEveryTextRoleMapsToAReadableDynamicTypeStyle() {
        for role in TextRole.allCases {
            XCTAssertTrue(DynamicTypeStyle.allCases.contains(role.textStyle))
            XCTAssertNotEqual(role.textStyle, .caption2, "\(role.rawValue) would be too small at default sizes")
        }
        XCTAssertTrue(TextRole.metricValue.usesMonospacedDigits)
        XCTAssertFalse(TextRole.body.usesRoundedDesign)
    }
}
