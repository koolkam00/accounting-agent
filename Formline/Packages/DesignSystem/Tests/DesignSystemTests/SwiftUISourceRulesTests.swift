import XCTest
@testable import DesignSystem

/// The SwiftUI layer is not compiled on Linux, so the rules it must follow are checked on its source text.
final class SwiftUISourceRulesTests: XCTestCase {
    /// Components the task requires; each lives in `SwiftUI/Components/<Name>.swift`.
    private let requiredComponents = [
        "StatusChip", "ConfidenceBadge", "VerdictPill", "EvidenceGradeBadge", "MetricRow", "BandGauge", "FocusCard",
        "InfoBanner", "Card", "SectionHeader", "EmptyStateView", "StageProgressView", "ButtonStyles", "IntervalText",
    ]

    func testEveryRequiredComponentFileExists() throws {
        let names = Set(try SourceFiles.components().map { $0.relativePath.replacingOccurrences(of: "SwiftUI/Components/", with: "") })
        for component in requiredComponents {
            XCTAssertTrue(names.contains(component + ".swift"), "missing SwiftUI/Components/\(component).swift")
        }
    }

    /// Contract A.7: SwiftUI-only code is wrapped, whole file, in `#if canImport(SwiftUI)`.
    func testEverySwiftUIFileIsWhollyGated() throws {
        let files = try SourceFiles.swiftUI()
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let code = file.codeLines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            XCTAssertEqual(code.first, "#if canImport(SwiftUI)", file.relativePath)
            XCTAssertEqual(code.last, "#endif", file.relativePath)
            XCTAssertTrue(file.code.contains("import SwiftUI"), file.relativePath)
        }
    }

    /// Nothing outside `SwiftUI/` may import SwiftUI, UIKit or AppKit: the tokens must build on Linux.
    func testPureLayerImportsNoUIFramework() throws {
        for file in try SourceFiles.all() where !file.relativePath.hasPrefix("SwiftUI/") {
            for framework in ["SwiftUI", "UIKit", "AppKit"] {
                XCTAssertFalse(file.code.contains("import \(framework)"), "\(file.relativePath) imports \(framework)")
            }
        }
    }

    /// "Text styles built ONLY from Dynamic Type text styles (no fixed font sizes)".
    func testNoFixedFontSizesAnywhere() throws {
        let banned = [#"\.system\(\s*size\s*:"#, #"Font\.custom\("#, #"systemFont\(\s*ofSize"#, #"\.font\(\s*\.system\(\s*size"#]
        for file in try SourceFiles.all() {
            for pattern in banned {
                XCTAssertEqual(SourceFiles.matches(pattern, in: file.code), [], "\(file.relativePath) uses a fixed font size")
            }
        }
    }

    /// Dynamic Type must never be capped below AX5 or switched off.
    func testDynamicTypeIsNeverCapped() throws {
        for file in try SourceFiles.swiftUI() {
            let code = file.code
            // The only allowed use of `.dynamicTypeSize(` is inside a preview, to show an accessibility size.
            let outsidePreviews = code.components(separatedBy: "#Preview").first ?? code
            XCTAssertFalse(outsidePreviews.contains(".dynamicTypeSize("), "\(file.relativePath) pins or caps Dynamic Type")
            XCTAssertFalse(code.contains(".minimumScaleFactor("), "\(file.relativePath) shrinks text instead of reflowing")
            XCTAssertEqual(SourceFiles.matches(#"\.lineLimit\(\s*[0-9]"#, in: code), [], "\(file.relativePath) truncates text")
        }
    }

    /// Every component: an accessibility label/value, and a `#Preview`.
    func testEveryComponentHasAccessibilityAndAPreview() throws {
        let files = try SourceFiles.components()
        XCTAssertGreaterThanOrEqual(files.count, requiredComponents.count)
        for file in files {
            XCTAssertTrue(file.code.contains("#Preview"), "\(file.relativePath) has no #Preview")
            XCTAssertTrue(file.code.contains(".accessibility"), "\(file.relativePath) sets no accessibility information")
        }
    }

    /// Colours come from tokens only, so every pairing stays inside the tested list.
    func testComponentsUseOnlyTokenColours() throws {
        let banned = [
            #"Color\.(red|green|blue|orange|yellow|pink|purple|teal|mint|indigo|cyan|brown|black|white|gray|primary|secondary|accentColor)\b"#,
            #"Color\(\s*(\.sRGB|red\s*:|white\s*:|hue\s*:|uiColor\s*:|nsColor\s*:|"[^"]*")"#,
            #"\.(foregroundStyle|fill|stroke|strokeBorder|background|tint)\(\s*\.(red|green|blue|orange|yellow|pink|purple|teal|mint|indigo|cyan|brown|black|white|gray|primary|secondary|tertiary|quaternary|tint)\b"#,
            #"\.foregroundColor\("#,
            #"Material\b|\.ultraThinMaterial|\.regularMaterial|\.thinMaterial|\.thickMaterial"#,
        ]
        for file in try SourceFiles.components() {
            for pattern in banned {
                XCTAssertEqual(SourceFiles.matches(pattern, in: file.code), [], "\(file.relativePath) uses a non-token colour")
            }
        }
    }

    /// "Animations respect accessibilityReduceMotion": components animate only through the motion-safe helper.
    func testAnimationsGoThroughTheReduceMotionHelper() throws {
        let files = try SourceFiles.swiftUI()
        let helper = files.first { $0.relativePath.hasSuffix("MotionSafeAnimation.swift") }
        XCTAssertNotNil(helper, "missing SwiftUI/MotionSafeAnimation.swift")
        XCTAssertTrue(helper?.code.contains("accessibilityReduceMotion") ?? false)
        for file in files where !file.relativePath.hasSuffix("MotionSafeAnimation.swift") {
            XCTAssertEqual(SourceFiles.matches(#"\.animation\(|withAnimation\(|\.transition\(|\.symbolEffect\(|\.phaseAnimator\(|\.keyframeAnimator\("#, in: file.code), [],
                           "\(file.relativePath) animates without checking Reduce Motion")
        }
    }

    /// Buttons: "minimum 44×44 pt targets".
    func testButtonStylesUseTheMinimumTapTarget() throws {
        let file = try XCTUnwrap(try SourceFiles.components().first { $0.relativePath.hasSuffix("ButtonStyles.swift") })
        XCTAssertTrue(file.code.contains("struct PrimaryButtonStyle"))
        XCTAssertTrue(file.code.contains("struct SecondaryButtonStyle"))
        XCTAssertGreaterThanOrEqual(SourceFiles.matches(#"minHeight:\s*Sizing\.minimumTapTarget"#, in: file.code).count, 1)
        XCTAssertGreaterThanOrEqual(SourceFiles.matches(#"minWidth:\s*Sizing\.minimumTapTarget"#, in: file.code).count, 1)
    }

    /// Horizontally arranged rows restack at accessibility sizes (ViewThatFits / AnyLayout).
    func testReflowHelpersExist() throws {
        let code = try SourceFiles.swiftUI().map(\.code).joined(separator: "\n")
        XCTAssertTrue(code.contains("AnyLayout("))
        XCTAssertTrue(code.contains("ViewThatFits"))
        XCTAssertTrue(code.contains("isAccessibilitySize"))
    }
}
