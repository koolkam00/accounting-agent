// swift-tools-version: 6.0
import PackageDescription

// HealthKitBridge: Form Drift, race reports and Fresh-vs-Tired from Apple Watch data (spec §4.5).
// The analysis is pure Swift and tested on Linux; the HealthKit adapter is iOS-only and READ-ONLY.
let package = Package(
    name: "HealthKitBridge",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "HealthKitBridge", targets: ["HealthKitBridge"])],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../TestSupport"),
        .package(path: "../../Resources"),
    ],
    targets: [
        .target(name: "HealthKitBridge", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(
            name: "HealthKitBridgeTests",
            dependencies: [
                "HealthKitBridge",
                .product(name: "Core", package: "Core"),
                .product(name: "HealthTestSupport", package: "TestSupport"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
