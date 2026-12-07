// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Meemo",
    platforms: [
        .macOS(.v26)
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        .target(
            name: "MeemoCore",
            resources: [.process("resources")]
        ),
        .executableTarget(
            name: "Meemo",
            dependencies: [
                "MeemoCore",
                .product(name: "Sparkle", package: "Sparkle")
            ]
        ),
        .testTarget(
            name: "MeemoTests",
            dependencies: ["MeemoCore", "Meemo"]
        )
    ]
)
