// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Beacon",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Beacon", targets: ["Beacon"])
    ],
    targets: [
        .executableTarget(
            name: "Beacon",
            path: "Sources/Beacon",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore")
            ]
        )
    ]
)
