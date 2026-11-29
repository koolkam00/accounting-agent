// swift-tools-version: 6.0
import PackageDescription

// Product analytics for Formline that never leaves the device: a closed vocabulary of coarse events and
// sinks that either discard them (the default) or keep them in memory and in a local file the runner can
// read and clear.
let package = Package(
    name: "Analytics",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "Analytics", targets: ["Analytics"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "Analytics", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "AnalyticsTests", dependencies: ["Analytics", .product(name: "Core", package: "Core")]),
    ],
    swiftLanguageModes: [.v6]
)
