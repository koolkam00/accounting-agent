// swift-tools-version: 6.0
import PackageDescription

// SCAFFOLD STUB: the MetricsKit task replaces this package (manifest, sources and tests).
let package = Package(
    name: "MetricsKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "MetricsKit", targets: ["MetricsKit"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "MetricsKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "MetricsKitTests", dependencies: ["MetricsKit"]),
    ],
    swiftLanguageModes: [.v6]
)
