// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PhotoBook",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "BookCore"),
        .executableTarget(name: "PhotoBook", dependencies: ["BookCore"]),
        .testTarget(name: "BookCoreTests", dependencies: ["BookCore"]),
        .testTarget(name: "PhotoBookTests", dependencies: ["PhotoBook", "BookCore"]),
    ],
    swiftLanguageModes: [.v5]
)
