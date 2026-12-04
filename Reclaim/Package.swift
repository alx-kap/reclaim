// swift-tools-version:6.0
import PackageDescription

// Reclaim: a native macOS app that helps free iCloud storage used by Photos and Messages.
// No third-party dependencies. See ../docs/ARCHITECTURE.md.
let package = Package(
    name: "Reclaim",
    platforms: [.macOS(.v15)],
    targets: [
        // Pure logic: scanners, models, scoring, the replace engine. No SwiftUI.
        .target(name: "ReclaimCore", path: "Sources/ReclaimCore"),
        // The SwiftUI app. Thin: views and view models only.
        .executableTarget(
            name: "Reclaim",
            dependencies: ["ReclaimCore"],
            path: "Sources/Reclaim"
        ),
        .testTarget(
            name: "ReclaimCoreTests",
            dependencies: ["ReclaimCore"],
            path: "Tests/ReclaimCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
