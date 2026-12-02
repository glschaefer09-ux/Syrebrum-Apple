// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SyrebrumKit",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "SyrebrumKit", targets: ["SyrebrumKit"]),
    ],
    targets: [
        .target(
            name: "SyrebrumKit",
            path: "Sources/SyrebrumKit"
        ),
        .testTarget(
            name: "SyrebrumKitTests",
            dependencies: ["SyrebrumKit"],
            path: "Tests/SyrebrumKitTests"
        ),
    ]
)
