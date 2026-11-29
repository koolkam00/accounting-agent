// swift-tools-version: 6.0
import PackageDescription

// GaitKit: pass segmentation, gait events, steps, scale and speed (spec §4.6, §4.1). Pure Swift, builds on Linux.
let package = Package(
    name: "GaitKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "GaitKit", targets: ["GaitKit"])],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .target(name: "GaitKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(
            name: "GaitKitTests",
            dependencies: [
                "GaitKit",
                .product(name: "Core", package: "Core"),
                .product(name: "TestSupport", package: "TestSupport"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
