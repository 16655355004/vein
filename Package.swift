// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Vein",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Vein", targets: ["Vein"])
    ],
    targets: [
        .executableTarget(
            name: "Vein",
            path: "Sources/Vein",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreServices"),
                .linkedFramework("QuartzCore")
            ]
        ),
        .testTarget(
            name: "VeinTests",
            dependencies: ["Vein"],
            path: "Tests/VeinTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
