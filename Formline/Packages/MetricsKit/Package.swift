// swift-tools-version: 6.0
import PackageDescription

// MetricsKit: metric definitions, confidence, MDC verdicts, bands, personal baseline and Focus ranking.
// Pure Swift: everything here builds and is unit-tested on Linux. The library depends on Core only;
// the tests also use TestSupport (synthetic runner) and FormlineResources (the real bands.json / evidence.json).
let package = Package(
    name: "MetricsKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "MetricsKit", targets: ["MetricsKit"])],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../TestSupport"),
        .package(path: "../../Resources"),
    ],
    targets: [
        .target(
            name: "MetricsKit",
            dependencies: [.product(name: "Core", package: "Core")]
        ),
        .testTarget(
            name: "MetricsKitTests",
            dependencies: [
                "MetricsKit",
                .product(name: "Core", package: "Core"),
                .product(name: "TestSupport", package: "TestSupport"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
