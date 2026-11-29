// swift-tools-version: 6.0
import PackageDescription

// SCAFFOLD STUB: the CaptureKit task replaces this package (manifest, sources and tests).
let package = Package(
    name: "CaptureKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "CaptureKit", targets: ["CaptureKit"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "CaptureKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "CaptureKitTests", dependencies: ["CaptureKit"]),
    ],
    swiftLanguageModes: [.v6]
)
