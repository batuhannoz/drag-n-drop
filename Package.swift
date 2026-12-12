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
            ]
        ),
        .testTarget(
            name: "RafTests",
            dependencies: ["Raf"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
    ]
)
