// swift-tools-version: 6.2
import PackageDescription

// Replays recorded swipes through the keyboard's own decoder, on the Mac. See ../README.md.
let package = Package(
    name: "swipe-eval",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../../../core/swift")],
    targets: [.executableTarget(name: "swipe-eval", dependencies: [.product(name: "DictationCore", package: "swift")])]
)
