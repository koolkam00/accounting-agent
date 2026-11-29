// swift-tools-version: 6.0
import PackageDescription

// AnalysisKit: the pipeline that turns a clip into a `SessionAnalysis` — or an honest refusal.
// Orchestration, refusal policy, versioning, progress and the one-at-a-time coordinator are pure Swift and build
// and are tested on Linux. The only Apple-framework code is one file behind `#if os(iOS)` (BackgroundTasks).
// The library depends on Core, PoseKit, GaitKit and MetricsKit; the tests also use TestSupport (synthetic runner)
// and FormlineResources (the real bands.json).
let package = Package(
    name: "AnalysisKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "AnalysisKit", targets: ["AnalysisKit"])],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../PoseKit"),
        .package(path: "../GaitKit"),
        .package(path: "../MetricsKit"),
        .package(path: "../TestSupport"),
        .package(path: "../../Resources"),
    ],
    targets: [
        .target(
            name: "AnalysisKit",
            dependencies: [
                .product(name: "Core", package: "Core"),
                .product(name: "PoseKit", package: "PoseKit"),
                .product(name: "GaitKit", package: "GaitKit"),
                .product(name: "MetricsKit", package: "MetricsKit"),
            ]
        ),
        .testTarget(
            name: "AnalysisKitTests",
            dependencies: [
                "AnalysisKit",
                .product(name: "Core", package: "Core"),
                .product(name: "PoseKit", package: "PoseKit"),
                .product(name: "GaitKit", package: "GaitKit"),
                .product(name: "MetricsKit", package: "MetricsKit"),
                .product(name: "TestSupport", package: "TestSupport"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
