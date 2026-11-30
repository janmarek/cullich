// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cullich",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Cullich", targets: ["Cullich"]),
        // Declared only so Xcode makes a CullichUI scheme: pick it to use the SwiftUI previews.
        .library(name: "CullichUI", targets: ["CullichUI"]),
    ],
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
