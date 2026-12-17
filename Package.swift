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
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.9.0"),
    ],
    targets: [
        .target(
            name: "ComposerCore",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown"),
            ],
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
        // UIKit tests: run them on an iOS simulator with xcodebuild.
        .testTarget(
            name: "SwiftlyComposerTests",
            dependencies: ["SwiftlyComposer"],
            exclude: ["__Snapshots__"],
            swiftSettings: swiftSettings
        ),
    ]
)
