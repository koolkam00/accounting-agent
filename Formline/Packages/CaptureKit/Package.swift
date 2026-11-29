// swift-tools-version: 6.0
import PackageDescription

// Guided capture for Formline: live gates, standing calibration, the capture state machine, spoken guidance and
// the recorder/camera/motion ports. The library depends on Core only (contract B2); TestSupport is a test-only
// dependency. AVFoundation and CoreMotion adapters are whole files inside `#if os(iOS)`.
let package = Package(
    name: "CaptureKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "CaptureKit", targets: ["CaptureKit"])],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .target(name: "CaptureKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(
            name: "CaptureKitTests",
            dependencies: [
                "CaptureKit",
                .product(name: "Core", package: "Core"),
                .product(name: "TestSupport", package: "TestSupport"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
