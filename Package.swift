// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MenuStat",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "MenuStatCore", targets: ["MenuStatCore"]),
        .executable(name: "MenuStatApp", targets: ["MenuStatApp"]),
        .executable(name: "menustat", targets: ["MenuStatCLI"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", .upToNextMinor(from: "1.7.1"))
    ],
    targets: [
        .target(
            name: "MenuStatCore",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "MenuStatApp",
            dependencies: ["MenuStatCore"],
            path: "Sources/MenuStat",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .target(
            name: "MenuStatCLIKit",
            dependencies: [
                "MenuStatCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        ),
        .executableTarget(
            name: "MenuStatCLI",
            dependencies: ["MenuStatCLIKit"]
        ),
        .testTarget(
            name: "MenuStatTests",
            dependencies: [
                "MenuStatApp",
                "MenuStatCLIKit",
                "MenuStatCore"
            ]
        )
    ]
)
