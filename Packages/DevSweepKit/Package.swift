// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DevSweepKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DevSweepKit", targets: ["DevSweepKit"])
    ],
    targets: [
        .target(name: "DevSweepKit"),
        .testTarget(name: "DevSweepKitTests", dependencies: ["DevSweepKit"])
    ]
)
