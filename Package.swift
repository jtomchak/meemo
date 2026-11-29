// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Meemo",
    platforms: [
        .macOS(.v26)
    ],
    targets: [
        .target(
            name: "MeemoCore",
            resources: [.process("resources")]
        ),
        .executableTarget(
            name: "Meemo",
            dependencies: ["MeemoCore"]
        ),
        .testTarget(
            name: "MeemoTests",
            dependencies: ["MeemoCore", "Meemo"]
        )
    ]
)
