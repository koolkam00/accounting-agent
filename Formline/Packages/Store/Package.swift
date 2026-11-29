// swift-tools-version: 6.0
import PackageDescription

// Persistence for Formline: repository protocols, in-memory implementations (Linux tests, previews, UI tests),
// the media folder, local export and erase, and the SwiftData stores (Apple platforms only).
let package = Package(
    name: "Store",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "Store", targets: ["Store"])],
    dependencies: [.package(path: "../Core")],
    targets: [
        .target(name: "Store", dependencies: [.product(name: "Core", package: "Core")]),
        .testTarget(name: "StoreTests", dependencies: ["Store", .product(name: "Core", package: "Core")]),
    ],
    swiftLanguageModes: [.v6]
)
