// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "fmgr",
    platforms: [
        .macOS("14.2")
    ],
    products: [
        .library(name: "FmgrCore", targets: ["FmgrCore"]),
        .executable(name: "fmgr", targets: ["fmgr"]),
    ],
    targets: [
        .target(
            name: "FmgrCore"
        ),
        .executableTarget(
            name: "fmgr",
            dependencies: ["FmgrCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Quartz"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ImageIO"),
            ]
        ),
        .testTarget(
            name: "FmgrCoreTests",
            dependencies: ["FmgrCore"]
        ),
    ]
)
