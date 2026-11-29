// swift-tools-version: 6.0
import PackageDescription

// The rules for what may ever leave the device, written down and tested before any sync code exists
// (App Store Guideline 5.1.3(ii)). The MVP ships no sync: the only engine in this package does nothing.
let package = Package(
    name: "Sync",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "Sync", targets: ["Sync"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "Sync", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "SyncTests", dependencies: ["Sync", .product(name: "Core", package: "Core")]),
    ],
    swiftLanguageModes: [.v6]
)
