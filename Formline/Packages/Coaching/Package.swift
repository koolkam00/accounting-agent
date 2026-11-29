// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Coaching",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "Coaching", targets: ["Coaching"])],
    dependencies: [
        .package(path: "../Core"),
        .package(path: "../../Resources"),
    ],
    targets: [
        .target(
            name: "Coaching",
            dependencies: [.product(name: "Core", package: "Core")]
        ),
        .testTarget(
            name: "CoachingTests",
            dependencies: [
                "Coaching",
                .product(name: "Core", package: "Core"),
                .product(name: "FormlineResources", package: "Resources"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
