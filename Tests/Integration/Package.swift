// swift-tools-version: 6.0
import PackageDescription

// 仅用于联合验收，不向应用提供库。
let package = Package(
    name: "BlackBoxChecks",
    platforms: [.macOS(.v13), .iOS(.v16)],
    dependencies: [
        .package(path: "../../Packages/BlackBoxApplication"),
        .package(path: "../../Packages/ExperimentCore"),
        .package(path: "../../Packages/ResearchCore"),
        .package(path: "../../Packages/NeuralEngine"),
        .package(path: "../../Packages/StorageCore")
    ],
    targets: [
        .executableTarget(name: "InterruptionProbe", dependencies: ["ExperimentCore", "NeuralEngine"]),
        .testTarget(name: "IntegrationTests", dependencies: [
            "BlackBoxApplication", "ExperimentCore", "ResearchCore", "NeuralEngine", "StorageCore"
        ], swiftSettings: [
            .unsafeFlags(["-disable-cmo"], .when(platforms: [.windows], configuration: .release))
        ])
    ]
)
