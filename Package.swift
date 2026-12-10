// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AirMov",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "AirMov", targets: ["AirMov"]),
        .library(name: "AirMovKit", targets: ["AirMovKit"]),
    ],
    targets: [
        .target(
            name: "AirMovKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "AirMov",
            dependencies: ["AirMovKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AirMovKitTests",
            dependencies: ["AirMovKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
