// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cullich",
    platforms: [.macOS(.v26)],
    targets: [
        // Everything that touches the filesystem or ImageIO, with no UI. Unit-tested.
        .target(name: "CullichCore"),
        // The SwiftUI app.
        .executableTarget(name: "Cullich", dependencies: ["CullichCore"]),
        .testTarget(name: "CullichCoreTests", dependencies: ["CullichCore"]),
    ]
)
