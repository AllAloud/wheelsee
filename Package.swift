// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WheelSee",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "WheelSeeCore", targets: ["WheelSeeCore"]),
        .library(name: "CWheelSeeSPI", targets: ["CWheelSeeSPI"]),
        .library(name: "WheelSeeMacOS", targets: ["WheelSeeMacOS"]),
        .executable(name: "WheelSee", targets: ["WheelSee"]),
        .executable(name: "wheelsee-probe", targets: ["wheelsee-probe"]),
        .executable(name: "wheelsee-bench", targets: ["wheelsee-bench"])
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
        .target(
            name: "WheelSeeMacOS",
            dependencies: ["WheelSeeCore", "CWheelSeeSPI"],
            path: "Sources/WheelSeeMacOS",
            linkerSettings: [
                .linkedFramework("AppKit", .when(platforms: [.macOS])),
                .linkedFramework("ApplicationServices", .when(platforms: [.macOS])),
                .linkedFramework("CoreGraphics", .when(platforms: [.macOS])),
                .linkedFramework("IOKit", .when(platforms: [.macOS])),
                .linkedFramework("ServiceManagement", .when(platforms: [.macOS]))
            ]
        ),
        .executableTarget(
            name: "WheelSee",
            dependencies: ["WheelSeeCore", "WheelSeeMacOS"],
            path: "Sources/WheelSeeApp",
            linkerSettings: [
                .linkedFramework("AppKit", .when(platforms: [.macOS])),
                .linkedFramework("SwiftUI", .when(platforms: [.macOS]))
            ]
        ),
        .executableTarget(
            name: "wheelsee-probe",
            dependencies: ["WheelSeeCore", "CWheelSeeSPI", "WheelSeeMacOS"],
            path: "Sources/wheelsee-probe"
        ),
        .executableTarget(
            name: "wheelsee-bench",
            dependencies: ["WheelSeeCore"],
            path: "Sources/wheelsee-bench"
        ),
        .testTarget(
            name: "WheelSeeCoreTests",
            dependencies: ["WheelSeeCore"],
            path: "Tests/WheelSeeCoreTests"
        ),
        .testTarget(
            name: "WheelSeeMacOSTests",
            dependencies: ["WheelSeeCore", "CWheelSeeSPI", "WheelSeeMacOS"],
            path: "Tests/WheelSeeMacOSTests"
        )
    ]
)
