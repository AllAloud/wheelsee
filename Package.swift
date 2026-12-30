// swift-tools-version: 5.10
import PackageDescription
import Foundation

// Explicitly opt in so ordinary offline/source builds remain dependency-free.
let enableUpdater = ProcessInfo.processInfo.environment["WHEELSEE_ENABLE_UPDATER"] == "1"
let updaterTargets: [Target] = enableUpdater ? [
    .binaryTarget(name: "Sparkle",
                  url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-for-Swift-Package-Manager.zip",
                  checksum: "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68")
] : []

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
            dependencies: ["WheelSeeCore", "WheelSeeMacOS"] + (enableUpdater ? ["Sparkle"] : []),
            path: "Sources/WheelSeeApp",
            swiftSettings: enableUpdater ? [.define("WHEELSEE_UPDATER")] : [],
            linkerSettings: [
                .linkedFramework("AppKit", .when(platforms: [.macOS])),
                .linkedFramework("SwiftUI", .when(platforms: [.macOS]))
            ] + (enableUpdater ? [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path/../Frameworks"])] : [])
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
    ] + updaterTargets
)
