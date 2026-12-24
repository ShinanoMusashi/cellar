// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "cellar",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
    ],
    targets: [
        .target(name: "CellarCore"),
        .executableTarget(
            name: "cellar",
            dependencies: [
                "CellarCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        // Basic SwiftUI frontend (a Lutris-like library/launcher over CellarCore).
        .executableTarget(
            name: "CellarApp",
            dependencies: ["CellarCore"]
        ),
    ]
)
