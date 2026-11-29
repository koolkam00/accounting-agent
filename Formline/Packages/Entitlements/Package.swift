// swift-tools-version: 6.0
import PackageDescription

// Free vs Pro for Formline: tiers, feature gating, subscription offers, the paywall's timing and disclosure
// rules (App Store Guideline 3.1.2), a scripted provider for the simulator, and the StoreKit 2 adapter (iOS only).
let package = Package(
    name: "Entitlements",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "Entitlements", targets: ["Entitlements"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "Entitlements", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "EntitlementsTests", dependencies: ["Entitlements", .product(name: "Core", package: "Core")]),
    ],
    swiftLanguageModes: [.v6]
)
