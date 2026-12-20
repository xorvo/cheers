// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "cheers",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [
        // Pinned below 1.6: newer releases assume a bleeding-edge Swift
        // toolchain (compiler/stdlib mismatch breaks builds on older CLT).
        .package(url: "https://github.com/apple/swift-argument-parser.git", "1.4.0"..<"1.6.0")
    ],
    targets: [
        .executableTarget(
            name: "cheers",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/cheers"
        ),
        .testTarget(name: "cheersTests", dependencies: ["cheers"])
    ]
)
