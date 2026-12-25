// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MicDropMac",
    platforms: [.macOS(.v26)],
    dependencies: [.package(name: "Core", path: "../../core/swift")],
    targets: [
        .executableTarget(name: "MicDropMac", dependencies: [.product(name: "DictationCore", package: "Core")]),
        .testTarget(name: "MicDropMacTests", dependencies: ["MicDropMac"]),
    ],
    swiftLanguageModes: [.v5]
)
