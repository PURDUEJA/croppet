// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Marquee",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Marquee"),
        .testTarget(name: "MarqueeTests", dependencies: ["Marquee"]),
    ]
)
