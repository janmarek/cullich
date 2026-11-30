// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cullich",
    platforms: [.macOS(.v26)],
    targets: [
        // Everything that touches the filesystem or ImageIO, with no UI. Unit-tested.
        .target(name: "CullichCore"),
        // The SwiftUI views and the app model. A library rather than part of the app, because
        // Xcode previews don't work in a package's executable target.
        .target(name: "CullichUI", dependencies: ["CullichCore"]),
        // The app itself: only the `@main` entry point.
        .executableTarget(name: "Cullich", dependencies: ["CullichUI"]),
        .testTarget(name: "CullichCoreTests", dependencies: ["CullichCore"]),
    ]
)
