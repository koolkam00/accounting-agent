// swift-tools-version: 6.0
import PackageDescription

// SCAFFOLD STUB: the PoseKit task replaces this package (manifest, sources and tests).
let package = Package(
    name: "PoseKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "PoseKit", targets: ["PoseKit"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "PoseKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "PoseKitTests", dependencies: ["PoseKit"]),
    ],
    swiftLanguageModes: [.v6]
)
