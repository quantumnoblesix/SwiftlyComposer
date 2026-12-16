// swift-tools-version: 6.4

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
]

let package = Package(
    name: "SwiftlyComposer",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        // The full composer: model, rendering and UI.
        .library(name: "SwiftlyComposer", targets: ["SwiftlyComposer"]),
        // The platform-independent editing engine on its own.
        .library(name: "ComposerCore", targets: ["ComposerCore"]),
    ],
    targets: [
        .target(
            name: "ComposerCore",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "SwiftlyComposer",
            dependencies: ["ComposerCore"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ComposerCoreTests",
            dependencies: ["ComposerCore"],
            swiftSettings: swiftSettings
        ),
    ]
)
