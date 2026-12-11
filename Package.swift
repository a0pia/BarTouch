// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BarTouch",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BarTouch", path: "Sources/BarTouch"),
        .testTarget(name: "BarTouchTests", dependencies: ["BarTouch"], path: "Tests/BarTouchTests"),
    ]
)
