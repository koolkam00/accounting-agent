// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DesignSystem",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "DesignSystem", targets: ["DesignSystem"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(
            name: "DesignSystem",
            dependencies: [.product(name: "Core", package: "Core")]
        ),
        .testTarget(
            name: "DesignSystemTests",
            dependencies: ["DesignSystem", .product(name: "Core", package: "Core")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
