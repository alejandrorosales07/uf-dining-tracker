// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DiningCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "DiningCore", targets: ["DiningCore"])],
    targets: [
        .target(name: "DiningCore"),
        .testTarget(name: "DiningCoreTests", dependencies: ["DiningCore"])
    ]
)
