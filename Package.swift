// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Croppet",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Croppet"),
        .testTarget(name: "CroppetTests", dependencies: ["Croppet"]),
    ]
)
