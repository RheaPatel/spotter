// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SquatCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SquatCore", targets: ["SquatCore"]),
    ],
    targets: [
        .target(name: "SquatCore"),
        .testTarget(name: "SquatCoreTests", dependencies: ["SquatCore"]),
    ]
)
