// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DockClamshell",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(
            name: "dock-clamshell",
            targets: ["dock-clamshell"]
        ),
    ],
    targets: [
        .target(
            name: "DockClamshellCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .executableTarget(
            name: "dock-clamshell",
            dependencies: ["DockClamshellCore"]
        ),
        .testTarget(
            name: "DockClamshellTests",
            dependencies: ["DockClamshellCore"]
        ),
    ]
)
