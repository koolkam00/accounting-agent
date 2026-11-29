// swift-tools-version: 6.0
import PackageDescription

// SCAFFOLD STUB: the AnalysisKit task replaces this package (manifest, sources and tests).
let package = Package(
    name: "AnalysisKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "AnalysisKit", targets: ["AnalysisKit"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "AnalysisKit", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "AnalysisKitTests", dependencies: ["AnalysisKit"]),
    ],
    swiftLanguageModes: [.v6]
)
