// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "ReleaseDisk",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "ReleaseDisk", targets: ["ReleaseDisk"])
    ],
    targets: [
        .executableTarget(
            name: "ReleaseDisk",
            path: "Sources/ReleaseDisk",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "ReleaseDiskTests",
            dependencies: ["ReleaseDisk"],
            path: "Tests/ReleaseDiskTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
