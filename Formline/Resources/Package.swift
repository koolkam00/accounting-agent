// swift-tools-version: 6.0
import PackageDescription

// The Resources folder is itself a package so every module (and the app) can load the same data files.
let package = Package(
    name: "FormlineResources",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "FormlineResources", targets: ["FormlineResources"])],
    targets: [
        .target(
            name: "FormlineResources",
            path: ".",
            exclude: ["Tests", "Formline.storekit"],
            sources: ["Swift"],
            resources: [.copy("Bands"), .copy("Evidence"), .copy("Drills"), .copy("Fixtures")]
        ),
        .testTarget(
            name: "FormlineResourcesTests",
            dependencies: ["FormlineResources"],
            path: "Tests/FormlineResourcesTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
