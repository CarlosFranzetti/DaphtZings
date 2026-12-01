// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "LaserCade",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LaserCadeCore", targets: ["LaserCadeCore"]),
        .executable(name: "LaserCade", targets: ["LaserCade"])
    ],
    targets: [
        .target(
            name: "LaserCadeCore",
            path: "Sources/LaserCadeCore"
        ),
        .executableTarget(
            name: "LaserCade",
            dependencies: ["LaserCadeCore"],
            path: "Sources/LaserCade",
            resources: [.copy("Resources/data")]
        ),
        .testTarget(
            name: "LaserCadeCoreTests",
            dependencies: ["LaserCadeCore"],
            path: "Tests/LaserCadeCoreTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
