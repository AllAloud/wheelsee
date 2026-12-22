// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WheelSee",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "WheelSeeCore", targets: ["WheelSeeCore"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "CWheelSeeSPI",
            path: "Sources/CWheelSeeSPI",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("IOKit")
            ]
        ),
        .target(
            name: "WheelSeeCore",
            path: "Sources/WheelSeeCore"
        ),
        .testTarget(
            name: "WheelSeeCoreTests",
            dependencies: ["WheelSeeCore", "CWheelSeeSPI"],
            path: "Tests/WheelSeeCoreTests"
        )
    ]
)
