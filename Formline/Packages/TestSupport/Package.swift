// swift-tools-version: 6.0
import PackageDescription

// TestSupport is a normal library (not a test-only target): the app links it for simulated mode (contract B4).
let package = Package(
    name: "TestSupport",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [
        .library(name: "TestSupport", targets: ["TestSupport"]),
        // Synthetic HealthKit workouts with known drift, and the fixture `HealthDataSource` (simulated mode, tests).
        .library(name: "HealthTestSupport", targets: ["HealthTestSupport"]),
    ],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../../Resources"),
    ],
    targets: [
        .target(
            name: "TestSupport",
            dependencies: [
                .product(name: "Core", package: "Core"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
        .testTarget(
            name: "TestSupportTests",
            dependencies: [
                "TestSupport",
                .product(name: "Core", package: "Core"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
        .target(
            name: "HealthTestSupport",
            dependencies: [
                .product(name: "Core", package: "Core"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
        .testTarget(
            name: "HealthTestSupportTests",
            dependencies: [
                "HealthTestSupport",
                .product(name: "Core", package: "Core"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
