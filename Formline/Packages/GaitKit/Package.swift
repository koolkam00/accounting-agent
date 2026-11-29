// swift-tools-version: 6.0
import PackageDescription

// SCAFFOLD STUB: the GaitKit task replaces this package (manifest, sources and tests).
let package = Package(
    name: "GaitKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "GaitKit", targets: ["GaitKit"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "GaitKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "GaitKitTests", dependencies: ["GaitKit"]),
    ],
    swiftLanguageModes: [.v6]
)
