// swift-tools-version: 6.0
import PackageDescription

// PoseKit: from video frames to the runner's pose track.
// Pure logic (runner tracking, track building, smoothing, pose quality) builds and is tested on Linux;
// the Vision and Core ML adapters are whole files behind `#if os(iOS)`.
let package = Package(
    name: "PoseKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "PoseKit", targets: ["PoseKit"])],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../TestSupport"),
    ],
    targets: [
        .target(name: "PoseKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(
            name: "PoseKitTests",
            dependencies: [
                "PoseKit",
                .product(name: "Core", package: "Core"),
                .product(name: "TestSupport", package: "TestSupport"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
