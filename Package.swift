// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Spotter",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Spotter", path: "Sources/Spotter")
    ]
)
