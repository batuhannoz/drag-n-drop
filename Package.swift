// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "Raf",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "Raf", targets: ["Raf"]),
    ],
    targets: [
        .executableTarget(
            name: "Raf",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
            linkerSettings: [
                // FoundationModels only exists on macOS 26+; weak-link it so
                // the app still launches on macOS 14/15.
                .unsafeFlags(["-weak_framework", "FoundationModels"]),
            ]
        ),
        .testTarget(
            name: "RafTests",
            dependencies: ["Raf"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
            linkerSettings: [
                .unsafeFlags(["-weak_framework", "FoundationModels"]),
            ]
        ),
    ]
)
