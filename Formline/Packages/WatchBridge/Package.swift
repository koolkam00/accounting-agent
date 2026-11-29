// swift-tools-version: 6.0
import PackageDescription

// What the iPhone and the Apple Watch say to each other, and the links that need no Watch framework:
// a loopback pair for tests and the simulator, and the MVP default that carries nothing.
// The Watch app is v1.1 (flag `watchCompanion`); the adapter over Apple's Watch link arrives with it.
let package = Package(
    name: "WatchBridge",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "WatchBridge", targets: ["WatchBridge"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "WatchBridge", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "WatchBridgeTests", dependencies: ["WatchBridge", .product(name: "Core", package: "Core")]),
    ],
    swiftLanguageModes: [.v6]
)
