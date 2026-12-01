// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DaphtZings",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DaphtZingsCore", targets: ["DaphtZingsCore"]),
        .executable(name: "DaphtZings", targets: ["DaphtZings"])
    ],
    targets: [
        .target(
            name: "DaphtZingsCore",
            path: "Sources/DaphtZingsCore"
        ),
        .executableTarget(
            name: "DaphtZings",
            dependencies: ["DaphtZingsCore"],
            path: "Sources/DaphtZings",
            resources: [.copy("Resources/data")]
        ),
        .testTarget(
            name: "DaphtZingsCoreTests",
            dependencies: ["DaphtZingsCore"],
            path: "Tests/DaphtZingsCoreTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
