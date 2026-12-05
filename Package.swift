// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Spotter",
    platforms: [.macOS(.v14)],
    dependencies: [
        // In-app updates. Feed and downloads live in the public Spotter-releases repository.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
        // On-device neural voice for the mascot (Apache-2.0). The voice model itself is downloaded on request.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.5")
    ],
    targets: [
        .executableTarget(
            name: "Spotter",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "FluidAudio", package: "FluidAudio"),
            ],
            path: "Sources/Spotter",
            linkerSettings: [
                // Lets the binary find Sparkle.framework inside Spotter.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                // And next to the bare binary, so development builds (.build/debug/Spotter) run too.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"])
            ]
        ),
        .testTarget(name: "SpotterTests", dependencies: ["Spotter"], path: "Tests/SpotterTests"),
    ]
)
