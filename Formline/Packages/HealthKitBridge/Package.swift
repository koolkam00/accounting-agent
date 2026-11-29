// swift-tools-version: 6.0
import PackageDescription

// SCAFFOLD STUB: the HealthKitBridge task replaces this package (manifest, sources and tests).
let package = Package(
    name: "HealthKitBridge",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "HealthKitBridge", targets: ["HealthKitBridge"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "HealthKitBridge", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "HealthKitBridgeTests", dependencies: ["HealthKitBridge"]),
    ],
    swiftLanguageModes: [.v6]
)
