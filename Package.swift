// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WheelSee",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "WheelSeeCore", targets: ["WheelSeeCore"]),
        .library(name: "CWheelSeeSPI", targets: ["CWheelSeeSPI"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "CWheelSeeSPI",
            path: "Sources/CWheelSeeSPI",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-Wall", "-Wextra"])
            ],
            linkerSettings: [
                .linkedFramework("CoreGraphics", .when(platforms: [.macOS])),
                .linkedFramework("CoreFoundation", .when(platforms: [.macOS]))
            ]
        ),
        .target(
            name: "WheelSeeCore",
            path: "Sources/WheelSeeCore"
        ),
        .testTarget(
            name: "WheelSeeCoreTests",
            dependencies: ["WheelSeeCore"],
            path: "Tests/WheelSeeCoreTests"
        )
    ]
)
